--!strict
-- Server quyết định tốc độ: đi, chạy, ngồi, bò; giữ stamina; phát tiếng ồn khi chạy.
-- Client chỉ xin qua Remote Sprint, Crouch (Controllers/Player/Movement).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local RoleService = require(script.Parent.RoleService)
local NoiseService = require(script.Parent.Parent.World.NoiseService)
local DebugService = require(script.Parent.Parent.Core.DebugService)
local PlayerState = require(script.Parent.PlayerState)

local MOVING_SPEED = 1          -- tốc độ ngang dưới mức này coi như đứng yên
local NOISE_EVERY_SECONDS = 0.5 -- đang chạy thì phát tiếng ồn mỗi 0,5 giây
local STAMINA_STEP = 0.01       -- chỉ ghi Attribute khi stamina đổi ít nhất 1%

type Boost = { mult: number, untilTime: number }

type MoveState = {
	sprintHeld: boolean, -- client báo đang giữ phím chạy
	crouching: boolean,
	crawling: boolean,   -- nằm bò (KnockdownService gọi SetCrawl)
	stamina: number,     -- 0–1
	exhausted: boolean,  -- đã cạn sạch: khóa chạy tới khi hồi tới RestRatio của nhân vật (thường là đầy)
	noiseTimer: number,
	boosts: { [string]: Boost },
	noSprint: { [string]: boolean }, -- lý do đang cấm chạy (ví dụ đang mang hồ sơ của task)
}

local MovementService = {}

local states: { [Player]: MoveState } = {}

local function setup(p: Player)
	states[p] = {
		sprintHeld = false,
		crouching = false,
		crawling = false,
		stamina = 1,
		exhausted = false,
		noiseTimer = 0,
		boosts = {},
		noSprint = {},
	}
	p:SetAttribute("Stamina", 1)
    p:SetAttribute("MoveMode", "Walk")
end

local function humanoidAndRoot(p: Player): (Humanoid?, BasePart?)
	local character = p.Character
	if character == nil then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil, nil
	end
	return humanoid, root
end

local function boostMultiplier(state: MoveState, now: number): number
	local mult = 1
	for id, boost in state.boosts do
		if now >= boost.untilTime then
			state.boosts[id] = nil
		else
			mult *= boost.mult
		end
	end
	return mult
end

local function update(p: Player, state: MoveState, dt: number, now: number)
	local humanoid, root = humanoidAndRoot(p)
	if humanoid == nil or root == nil then
		return
	end

	-- Hết sanity (Dead): đứng yên tại chỗ tới hết đêm
	if PlayerState.Get(p) == "Dead" then
		if humanoid.WalkSpeed ~= 0 then
			humanoid.WalkSpeed = 0
		end
		if humanoid.JumpHeight ~= 0 then
			humanoid.JumpHeight = 0
		end
		return
	end

	local velocity = root.AssemblyLinearVelocity
	local moving = Vector3.new(velocity.X, 0, velocity.Z).Magnitude > MOVING_SPEED

	local sprinting = state.sprintHeld
		and moving
		and not state.crouching
		and not state.crawling
		and not state.exhausted
		and next(state.noSprint) == nil

	-- Stamina: chạy thì trừ, không chạy thì hồi
	if sprinting then
		local runSeconds = Config.Stamina.RunSeconds * RoleService.Stat(p, "StaminaDuration")
		state.stamina = math.max(0, state.stamina - dt / runSeconds)
		if state.stamina == 0 then
			state.exhausted = true
			sprinting = false
		end
	else
		local refillSeconds = Config.Stamina.RefillSeconds / RoleService.Stat(p, "StaminaRefill")
		state.stamina = math.min(1, state.stamina + dt / refillSeconds)
		if state.exhausted and state.stamina >= RoleService.Stat(p, "RestRatio") then
			state.exhausted = false
		end
	end

	-- Chỉ ghi Attribute khi đổi đủ nhiều, hoặc vừa chạm đúng 0 hay 1
	local shown = p:GetAttribute("Stamina") :: number?
	local atEdge = state.stamina == 0 or state.stamina == 1
	if shown == nil or math.abs(shown - state.stamina) >= STAMINA_STEP or (atEdge and shown ~= state.stamina) then
		p:SetAttribute("Stamina", state.stamina)
	end

	-- Tốc độ ứng theo từng MoveState
	local speed: number
	local boost = boostMultiplier(state, now)
	if state.crawling then
		speed = Config.Stamina.CrawlSpeed
	elseif state.crouching then
		speed = Config.Stamina.CrouchSpeed
	elseif sprinting then
		speed = Config.Stamina.RunSpeed
		boost *= RoleService.Stat(p, "RunSpeed")
		if state.boosts.debug_fast == nil then
			boost = math.min(boost, Config.Stamina.MaxRunBoost)
		end
	else
		speed = Config.Stamina.WalkSpeed
	end
	speed *= boost

    if humanoid.WalkSpeed ~= speed then
		humanoid.WalkSpeed = speed
	end

	-- Chế độ di chuyển cho client đọc (âm bước chân, HUD): chỉ ghi khi đổi
	local mode = if state.crawling then "Crawl"
		elseif state.crouching then "Slow"
		elseif sprinting then "Run"
		else "Walk"
	if p:GetAttribute("MoveMode") ~= mode then
		p:SetAttribute("MoveMode", mode)
	end

	-- Tiếng ồn khi chạy
	if sprinting then
		state.noiseTimer -= dt
		if state.noiseTimer <= 0 then
			state.noiseTimer = NOISE_EVERY_SECONDS
			NoiseService.Emit(root.Position, Config.Noise.Run, "run", p) -- kèm người chạy: tính RunNoise của nhân vật
		end
	else
		state.noiseTimer = 0 -- lần chạy sau ồn ngay từ bước đầu
	end
end

-- API công khai 

function MovementService.SetCrawl(p: Player, on: boolean)
	local state = states[p]
	if state then
		state.crawling = on
	end
end

-- Tăng hoặc giảm tốc tạm thời; gọi lại cùng id thì ghi đè hiệu ứng cũ
function MovementService.AddSpeed(p: Player, id: string, mult: number, sec: number)
	local state = states[p]
	if state then
		state.boosts[id] = { mult = mult, untilTime = os.clock() + sec }
	end
end

-- Cộng stamina (nước tăng lực). amount 0–1 tính theo thanh đầy; cộng xong còn stamina thì hết khoá chạy
function MovementService.AddStamina(p: Player, amount: number)
	local state = states[p]
	if state and amount == amount then
		state.stamina = math.clamp(state.stamina + amount, 0, 1)
		if state.stamina > 0 then
			state.exhausted = false
		end
	end
end

-- Cấm chạy theo lý do (TaskService: đang mang vật có cờ NoSprint). Còn lý do nào thì vẫn cấm
function MovementService.SetNoSprint(p: Player, reason: string, on: boolean)
	local state = states[p]
	if state then
		if on then
			state.noSprint[reason] = true
		else
			state.noSprint[reason] = nil
		end
	end
end

function MovementService.Start()
	for _, p in Players:GetPlayers() do
		setup(p)
	end
	Players.PlayerAdded:Connect(setup)
	Players.PlayerRemoving:Connect(function(p)
		states[p] = nil
	end)

	-- KnockdownService chỉ cần đổi State; SetCrawl vẫn gọi tay được cho trường hợp khác.
	PlayerState.Changed:Connect(function(p: Player, old: string, new: string)
		if new == "Downed" then
			MovementService.SetCrawl(p, true)
		elseif old == "Downed" then
			MovementService.SetCrawl(p, false)
		end
	end)

	-- Client chỉ báo đang giữ phím; có được chạy hay không do update quyết định
	Net.OnServer("Sprint", function(p, on)
		local state = states[p]
		if state then
			state.sprintHeld = on
		end
	end)
	Net.OnServer("Crouch", function(p, on)
		local state = states[p]
		if state then
			state.crouching = on
		end
	end)
	-- Đang xem sơ đồ (giữ M): đi chậm tới khi gập lại
	Net.OnServer("MapOpen", function(p, open)
		if open then
			MovementService.AddSpeed(p, "map", Config.Minimap.SpeedMult, math.huge)
		else
			MovementService.AddSpeed(p, "map", 1, 0) -- hết hạn ngay
		end
	end)

	RunService.Heartbeat:Connect(function(dt)
		local now = os.clock()
		for p, state in states do
			update(p, state, dt, now)
		end
	end)

	DebugService.Register("speed", function(p)
		for _ = 1, 6 do
			local humanoid, root = humanoidAndRoot(p)
			local state = states[p]
			if humanoid and root and state then
				local v = root.AssemblyLinearVelocity
				local measured = Vector3.new(v.X, 0, v.Z).Magnitude
				-- Các điều kiện chặn chạy (xem update): in ra để biết vì sao không chạy được
				local blocks = {}
				if not state.sprintHeld then
					table.insert(blocks, "chưa giữ Shift (server chưa nhận Sprint true)")
				end
				if state.crouching then
					table.insert(blocks, "đang đi chậm (Crouch)")
				end
				if state.crawling then
					table.insert(blocks, "đang bò (Downed)")
				end
				if state.exhausted then
					table.insert(blocks, "cạn stamina, chờ hồi đầy")
				end
				for reason in state.noSprint do
					table.insert(blocks, "cấm chạy: " .. reason)
				end
				local slows = {}
				for id, boost in state.boosts do
					table.insert(slows, `{id}×{boost.mult}`)
				end
				print(
					`[Movement] {p.Name}: đo {string.format("%.1f", measured)} stud/giây, `
						.. `WalkSpeed {humanoid.WalkSpeed}, stamina {string.format("%.2f", state.stamina)}, `
						.. `State {PlayerState.Get(p)} · chặn chạy: {if #blocks > 0 then table.concat(blocks, ", ") else "không"}`
						.. ` · hệ số tốc độ: {if #slows > 0 then table.concat(slows, ", ") else "không"}`
				)
			end
			task.wait(0.5)
		end
	end)

	DebugService.Register("stamina", function(p, value)
		local state = states[p]
		local n = tonumber(value)
		if state and n then
			state.stamina = math.clamp(n, 0, 1)
			state.exhausted = state.stamina == 0
		end
	end)

	DebugService.Register("fast", function(p, value)
		if value == "off" then
			MovementService.AddSpeed(p, "debug_fast", 1, 0) -- hết hạn ngay
			print(`[Movement] {p.Name}: tắt tăng tốc`)
			return
		end
		local mult = tonumber(value) or 3
		MovementService.AddSpeed(p, "debug_fast", mult, math.huge)
		print(`[Movement] {p.Name}: tốc độ ×{mult}`)
	end)
end

return MovementService