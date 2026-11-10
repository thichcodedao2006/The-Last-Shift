--!strict
-- Services/Monsters/GuardAI (cụm K5 Quái vật) · Roadmap D2
-- Hành vi riêng của Guard, dựng trên khung chung MonsterAI (D1). Phần dùng chung đã có ở MonsterAI/Detection:
--   - D2.1 Tuần tra theo PatrolZone của khu (Route, Order, Dem). NightDirector thả mỗi khu có task một con
--     (MonsterAI.Spawn(kind, zone)), tối đa 3 khu. GuardAI.SpawnForNight(night) làm sẵn việc đó cho ai cần.
--   - D2.2 Dí cả trong tòa, mất dấu sau Config.Monster.LoseTrackSeconds (8) rồi về tuyến;
--     Đêm 1 nhạy hơn: Detection nhân Config.Monster.Night1Sensitivity rồi mới chặn trần.
-- Ở đây:
--   - D2.3 Guard nhạy sáng: mỗi đêm Config.Guard.LightSensitiveCount con (Attribute LightSensitive = true).
--     Người chơi bật đèn pin chiếu thẳng mặt con đó (lệch khỏi tâm chùm tối đa LightAngle độ, trong
--     LightRange stud, không bị chắn) liên tục LightSeconds giây thì nó lao tới người chiếu (MonsterAI.Hunt).
-- Lệnh debug: /debug guard                -- liệt kê Guard, con nào nhạy sáng, ai đang chiếu bao lâu
--             /debug guard sensitive      -- cho Guard gần mình nhất thành nhạy sáng (bỏ các con khác)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local KIND = "Guard"
local SENSITIVE_ATTRIBUTE = "LightSensitive"
local FACE_BELOW_TOP = 0.6 -- mặt Guard: thấp hơn đỉnh đầu bấy nhiêu stud
local LIGHT_HEIGHT = 1.5 -- đèn pin cầm ngang mắt: cao hơn HumanoidRootPart bấy nhiêu stud
local SEE_THROUGH = 0.5 -- part trong hơn mức này (kính) không chắn đèn
local MAX_HOPS = 6

local GuardAI = {}

local services: { [string]: any } = {}
local exposure: { [Model]: { [Player]: number } } = {} -- giây bị chiếu liên tục, theo Guard rồi theo người

local function guards(): { Model }
	local list = {}
	for _, model in services.MonsterAI.All() do
		if model:GetAttribute("Kind") == KIND and model.Parent == workspace then
			table.insert(list, model)
		end
	end
	return list
end

-- Đủ LightSensitiveCount con nhạy sáng: con mới sinh ra (hoặc con cũ bị xoá) thì chọn bù ngẫu nhiên
local function ensureSensitive(list: { Model })
	local count = 0
	local others = {}
	for _, model in list do
		if model:GetAttribute(SENSITIVE_ATTRIBUTE) == true then
			count += 1
		elseif model:GetAttribute(SENSITIVE_ATTRIBUTE) == nil then
			table.insert(others, model)
		end
	end
	while count < Config.Guard.LightSensitiveCount and #others > 0 do
		local model = table.remove(others, math.random(#others)) :: Model
		model:SetAttribute(SENSITIVE_ATTRIBUTE, true)
		count += 1
		print(`[GuardAI] {model.Name} (tuyến {model:GetAttribute("Route") or "?"}) nhạy sáng`)
	end
	for _, model in others do
		model:SetAttribute(SENSITIVE_ATTRIBUTE, false) -- đã chọn xong: đánh dấu để không chọn lại
	end
end

local function facePoint(model: Model): Vector3
	local cframe, size = model:GetBoundingBox()
	return cframe.Position + Vector3.new(0, size.Y / 2 - FACE_BELOW_TOP, 0)
end

-- Tia đèn từ `from` tới mặt Guard không bị vật đục chắn (kính, part trong suốt thì xuyên)
local function lightReaches(from: Vector3, face: Vector3, model: Model, character: Model): boolean
	local exclude: { Instance } = { character }
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	for _ = 1, MAX_HOPS do
		params.FilterDescendantsInstances = exclude
		local hit = workspace:Raycast(from, face - from, params)
		if hit == nil or hit.Instance:IsDescendantOf(model) then
			return true
		end
		if hit.Instance.Transparency < SEE_THROUGH then
			return false
		end
		table.insert(exclude, hit.Instance)
	end
	return false
end

-- Người này đang chiếu đèn thẳng mặt Guard không
local function shining(p: Player, model: Model, face: Vector3): boolean
	if not services.FlashlightService.IsOn(p) then
		return false
	end
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if character == nil or root == nil or not root:IsA("BasePart") then
		return false
	end
	local from = root.Position + Vector3.new(0, LIGHT_HEIGHT, 0)
	local toFace = face - from
	local g = Config.Guard
	if toFace.Magnitude > g.LightRange or toFace.Magnitude < 0.1 then
		return false
	end
	local look = services.FlashlightService.Look(p)
	if look.Magnitude < 0.01 then
		return false
	end
	if look.Unit:Dot(toFace.Unit) < math.cos(math.rad(g.LightAngle)) then
		return false
	end
	return lightReaches(from, face, model, character)
end

local function step(dt: number)
	local list = guards()
	ensureSensitive(list)
	local alive: { [Model]: boolean } = {}
	for _, model in list do
		alive[model] = true
		if model:GetAttribute(SENSITIVE_ATTRIBUTE) ~= true then
			continue
		end
		local times = exposure[model] or {}
		exposure[model] = times
		local face = facePoint(model)
		for _, p in Players:GetPlayers() do
			if shining(p, model, face) then
				times[p] = (times[p] or 0) + dt
				if times[p] >= Config.Guard.LightSeconds then
					times[p] = 0
					if services.MonsterAI.Hunt(model, p, true) then
						print(`[GuardAI] {model.Name} bị {p.Name} chiếu đèn {Config.Guard.LightSeconds} giây: lao tới`)
					end
				end
			else
				times[p] = nil
			end
		end
	end
	for model in exposure do
		if not alive[model] then
			exposure[model] = nil
		end
	end
end

-- Thả mỗi khu có task chưa xong một Guard (tối đa 3 khu). NightDirector đang tự làm việc này (C1.4);
-- hàm để sẵn cho ai cần thả Guard theo đêm mà không tự tìm khu.
function GuardAI.SpawnForNight(_night: number): { Model }
	local zones: { [number]: boolean } = {}
	for _, t in services.TaskService.Active() do
		if not t.done then
			zones[t.zone] = true
		end
	end
	local list = {}
	for zone in zones do
		local model = services.MonsterAI.Spawn(KIND, zone)
		if model then
			table.insert(list, model)
		end
	end
	return list
end

local function guardCommand(p: Player, action: string?)
	local list = guards()
	if action == "sensitive" then
		local character = p.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root == nil or not root:IsA("BasePart") or #list == 0 then
			error("Chưa có Guard (dùng /debug monster spawn Guard)")
		end
		local best, bestDistance = nil, math.huge
		for _, model in list do
			local distance = (model:GetPivot().Position - root.Position).Magnitude
			if distance < bestDistance then
				best, bestDistance = model, distance
			end
			model:SetAttribute(SENSITIVE_ATTRIBUTE, false)
		end
		(best :: Model):SetAttribute(SENSITIVE_ATTRIBUTE, true)
		print(`[GuardAI] {(best :: Model).Name} cách {math.floor(bestDistance)} stud giờ nhạy sáng`)
		return
	end
	print(`[GuardAI] {#list} Guard · nhạy sáng: chiếu thẳng mặt {Config.Guard.LightSeconds}s (lệch ≤ {Config.Guard.LightAngle}°, ≤ {Config.Guard.LightRange} stud)`)
	for _, model in list do
		local parts = {}
		for who, seconds in exposure[model] or {} do
			table.insert(parts, `{who.Name} {string.format("%.1f", seconds)}s`)
		end
		local pos = model:GetPivot().Position
		print(`[GuardAI]   {model.Name} · tuyến {model:GetAttribute("Route") or "?"} · ({math.floor(pos.X)}, {math.floor(pos.Y)}, {math.floor(pos.Z)})`
			.. `{if model:GetAttribute(SENSITIVE_ATTRIBUTE) == true then " · NHẠY SÁNG" else ""}`
			.. `{if #parts > 0 then " · đang bị chiếu: " .. table.concat(parts, ", ") else ""}`)
	end
end

function GuardAI.Init(s: { [string]: any })
	services = s
end

function GuardAI.Start()
	services.DebugService.Register("guard", guardCommand)
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed >= Config.Guard.LightCheckSeconds then
			step(elapsed)
			elapsed = 0
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		for _, times in exposure do
			times[p] = nil
		end
	end)
end

return GuardAI
