--!strict
-- Services/Player/FlashlightService (cụm K3 Người chơi)
-- Đèn pin của từng người (GDD 4.9, 4.11; Roadmap 4.3):
--   - Bật/tắt qua Remote Flashlight. Server tạo đèn trên đầu nhân vật nên mọi người thấy đèn của nhau
--     (xoay theo hướng nhìn nhận qua Remote Look). Máy của chính người chơi ẩn đèn này và vẽ đèn riêng bám
--     camera cho mượt (Controllers/Player/Flashlight), bật/tắt theo đúng đèn server.
--   - Pin dùng liên tục Config.Flashlight.BatterySeconds giây; ghi Battery (0–1), FlashlightOn.
--     Dưới LowThreshold thì nhấp nháy; hết pin thì tự tắt.
--   - Dùng được khi Alive hoặc Hiding; Downed giữ nguyên đèn; Dead thì tắt.
--   - Hình ảnh chùm sáng: Shared/FlashlightLight.
-- Lệnh debug: /debug battery <0–1>, /debug flick, /debug lookstats; vẽ tia nhìn: /debug draw look on
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local LightLook = require(ReplicatedStorage.Shared.FlashlightLight)
local Net = require(ReplicatedStorage.Shared.Net)

local FlashlightService = {}

local FLASHLIGHT = Config.Flashlight
local ATTACHMENT_NAME = "FlashlightAttachment" -- trong Head; chứa các đèn tên Hotspot, Spill, Glow
local BATTERY_STEP = 0.01 -- chỉ ghi Attribute khi pin đổi ít nhất 1%
local BLINK_SECONDS = 0.1 -- pin yếu: mỗi lần tắt chớp 0,1 giây...
local BLINK_GAP_MIN, BLINK_GAP_MAX = 1, 3 -- ...cách nhau 1–3 giây ngẫu nhiên
local LOOK_DRAW_EVERY = 0.2 -- nhịp vẽ tia nhìn khi bật nhóm "look"
local LOOK_DRAW_LENGTH = 20
local MIN_LOOK_LENGTH = 0.01 -- vector ngắn hơn coi như không hợp lệ

type LightState = {
	on: boolean, -- người chơi đang bật đèn (logic, kể cả lúc đang chập hay chớp)
	lit: boolean, -- đèn đang thật sự sáng
	battery: number, -- 0–1
	writtenBattery: number, -- giá trị Battery đã ghi lần cuối
	flickUntil: number, -- đang chập tới lúc này (os.clock)
	blinkUntil: number,
	nextBlink: number,
	look: Vector3?, -- hướng nhìn mới nhất, độ dài 1
	lookCount: number, -- số gói Look nhận được (cho /debug lookstats)
	lights: { Light }, -- các đèn trên đầu nhân vật
	attachment: Attachment?,
}

local Services: any
local states: { [Player]: LightState } = {}
local lookDrawTimer = 0
local lookStatsSince = os.clock()

-- CFrame xoay từ gốc theo hướng `dir` (không lỗi khi nhìn thẳng lên hay xuống)
local function lookRotation(dir: Vector3): CFrame
	local up = if math.abs(dir.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
	return CFrame.lookAt(Vector3.zero, dir, up)
end

-- Xoay đèn theo hướng nhìn: hướng được đổi sang hệ toạ độ của đầu nên đèn đi theo đầu
local function aimLight(state: LightState)
	local attachment = state.attachment
	local head = attachment and attachment.Parent
	if attachment == nil or state.look == nil or head == nil or not head:IsA("BasePart") then
		return
	end
	attachment.CFrame = CFrame.new(LightLook.Offset) * lookRotation(head.CFrame:VectorToObjectSpace(state.look))
end

local function setBattery(p: Player, state: LightState, value: number)
	state.battery = math.clamp(value, 0, 1)
	if math.abs(state.battery - state.writtenBattery) >= BATTERY_STEP or state.battery == 0 or state.battery == 1 then
		state.writtenBattery = state.battery
		p:SetAttribute("Battery", state.battery)
	end
end

local function setOn(p: Player, state: LightState, on: boolean)
	if on and state.battery <= 0 then
		return -- hết pin thì không bật được
	end
	if state.on == on then
		return
	end
	state.on = on
	state.nextBlink = os.clock()
	p:SetAttribute("FlashlightOn", on)
end

local function makeSpot(name: string, spec: { Brightness: number, Range: number, Angle: number }, shadows: boolean): SpotLight
	local light = Instance.new("SpotLight")
	light.Name = name
	light.Face = Enum.NormalId.Front -- chiếu theo hướng nhìn của Attachment
	light.Brightness = spec.Brightness
	light.Range = spec.Range
	light.Angle = spec.Angle
	light.Color = LightLook.Color
	light.Shadows = shadows
	light.Enabled = false
	return light
end

-- Gắn đèn lên đầu nhân vật mới (mỗi lần hồi sinh)
local function attachLight(state: LightState, character: Model)
	local head = character:WaitForChild("Head", 10)
	if head == nil or not head:IsA("BasePart") then
		return
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = ATTACHMENT_NAME
	attachment.Position = LightLook.Offset

	local lights: { Light } = {}
	local hotspot = makeSpot("Hotspot", LightLook.Hotspot, LightLook.Remote.HotspotShadows)
	hotspot.Parent = attachment
	table.insert(lights, hotspot)
	if LightLook.Remote.Spill then
		local spill = makeSpot("Spill", LightLook.Spill, false)
		spill.Parent = attachment
		table.insert(lights, spill)
	end
	if LightLook.Glow.Brightness > 0 then
		local glow = Instance.new("PointLight")
		glow.Name = "Glow"
		glow.Brightness = LightLook.Glow.Brightness
		glow.Range = LightLook.Glow.Range
		glow.Color = LightLook.Color
		glow.Shadows = false
		glow.Enabled = false
		glow.Parent = attachment
		table.insert(lights, glow)
	end

	attachment.Parent = head
	state.attachment = attachment
	state.lights = lights
	state.lit = false
	aimLight(state)
end

local function setup(p: Player)
	local state: LightState = {
		on = false,
		lit = false,
		battery = 1,
		writtenBattery = 1,
		flickUntil = 0,
		blinkUntil = 0,
		nextBlink = 0,
		look = nil,
		lookCount = 0,
		lights = {},
		attachment = nil,
	}
	states[p] = state
	p:SetAttribute("Battery", 1)
	p:SetAttribute("FlashlightOn", false)

	-- Gắn đèn khi có nhân vật; Head bị thay (MacDongPhuc gọi ApplyDescription, đổi vai trò...) thì gắn lại
	local function watch(character: Model)
		attachLight(state, character)
		character.ChildAdded:Connect(function(child)
			if child.Name == "Head" and child:IsA("BasePart") then
				local current = state.attachment
				if current == nil or current.Parent ~= child then
					attachLight(state, character)
				end
			end
		end)
	end
	if p.Character then
		task.spawn(watch, p.Character)
	end
	p.CharacterAdded:Connect(watch)
end

local function canToggle(p: Player): boolean
	local playerState = Services.PlayerState.Get(p)
	return playerState == "Alive" or playerState == "Hiding"
end

local function update(p: Player, state: LightState, dt: number, now: number)
	if state.on then
		setBattery(p, state, state.battery - dt / FLASHLIGHT.BatterySeconds)
		if state.battery <= 0 then
			setOn(p, state, false)
		elseif state.battery < FLASHLIGHT.LowThreshold and now >= state.nextBlink then
			state.blinkUntil = now + BLINK_SECONDS
			state.nextBlink = now + BLINK_GAP_MIN + math.random() * (BLINK_GAP_MAX - BLINK_GAP_MIN)
		end
	end

	local lit = state.on and now >= state.flickUntil and now >= state.blinkUntil
	if lit ~= state.lit then
		state.lit = lit
		for _, light in state.lights do
			light.Enabled = lit
		end
	end
end

-- Vẽ tia nhìn của từng người khi bật nhóm "look"
local function drawLooks()
	local DebugDraw = Services.DebugDraw
	if not DebugDraw.IsOn("look") then
		return
	end
	for p, state in states do
		local head = state.attachment and state.attachment.Parent
		if head and head:IsA("BasePart") then
			local dir = FlashlightService.Look(p)
			local color = if state.on then Color3.new(1, 1, 0.4) else Color3.new(0.5, 0.5, 0.5)
			DebugDraw.Line("look", head.Position, head.Position + dir * LOOK_DRAW_LENGTH, color, LOOK_DRAW_EVERY + 0.05)
		end
	end
end

function FlashlightService.Init(services)
	Services = services
end

function FlashlightService.Start()
	for _, p in Players:GetPlayers() do
		setup(p)
	end
	Players.PlayerAdded:Connect(setup)
	Players.PlayerRemoving:Connect(function(p)
		states[p] = nil
	end)

	-- Client gửi trạng thái muốn có: true là bật, false là tắt
	Net.OnServer("Flashlight", function(p: Player, value: any)
		local on = value :: boolean
		local state = states[p]
		if state and canToggle(p) then
			setOn(p, state, on)
		end
	end)

	-- Hướng nhìn: Net đã lọc kiểu, số hữu hạn và tần suất; ở đây loại vector rỗng và chuẩn hoá
	Net.OnServer("Look", function(p: Player, value: any)
		local dir = value :: Vector3
		local state = states[p]
		if state == nil or dir.Magnitude < MIN_LOOK_LENGTH then
			return
		end
		state.look = dir.Unit
		state.lookCount += 1
		aimLight(state)
	end)

	-- Chết/ Nằm bò cũng Tắt đèn
	Services.PlayerState.Changed:Connect(function(p: Player, _old: string, new: string)
		local state = states[p]
		if state and (new == "Downed" or new == "Dead") then
			setOn(p, state, false)
		end
	end)

	RunService.Heartbeat:Connect(function(dt)
		local now = os.clock()
		for p, state in states do
			update(p, state, dt, now)
		end
		lookDrawTimer += dt
		if lookDrawTimer >= LOOK_DRAW_EVERY then
			lookDrawTimer = 0
			drawLooks()
		end
	end)

	local DebugService = Services.DebugService
	DebugService.Register("battery", function(p: Player, ...: string)
		local value = ...
		local state = states[p]
		local n = tonumber(value)
		if state == nil or n == nil then
			error("Cách dùng: /debug battery <0–1>")
		end
		setBattery(p, state, n)
		print(`[Flashlight] {p.Name}: pin {string.format("%.2f", state.battery)}`)
	end)
	DebugService.Register("flick", function(p: Player)
		FlashlightService.Flick(p)
	end)
	-- In số gói Look mỗi giây của từng người (tính từ lần gọi trước)
	DebugService.Register("lookstats", function(_p: Player)
		local seconds = math.max(os.clock() - lookStatsSince, 0.001)
		for player, state in states do
			print(`[Flashlight] {player.Name}: {string.format("%.1f", state.lookCount / seconds)} gói Look/giây`)
			state.lookCount = 0
		end
		lookStatsSince = os.clock()
	end)
end

-- API công khai (docs/contracts.md)

function FlashlightService.IsOn(p: Player): boolean
	local state = states[p]
	return state ~= nil and state.on
end

-- Hướng đèn đang chiếu (hướng nhìn mới nhất); chưa nhận được thì lấy hướng nhân vật
function FlashlightService.Look(p: Player): Vector3
	local state = states[p]
	if state and state.look then
		return state.look
	end
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.CFrame.LookVector else Vector3.new(0, 0, -1)
end

-- Chập đèn FlickSeconds giây (khi quái bắt đầu dí)
function FlashlightService.Flick(p: Player)
	local state = states[p]
	if state and state.on then
		state.flickUntil = os.clock() + FLASHLIGHT.FlickSeconds
	end
end

-- Sạc đầy pin (pin dự phòng)
function FlashlightService.Recharge(p: Player)
	local state = states[p]
	if state then
		setBattery(p, state, 1)
	end
end

return FlashlightService
