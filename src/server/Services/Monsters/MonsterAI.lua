--!strict
-- Services/Monsters/MonsterAI (cụm K5 Quái vật)
-- Khung chung cho mọi loại quái (Roadmap D1). Hiện có:
--   - Spawn: nhân bản model mẫu ServerStorage/Monsters/<kind> (Model có Humanoid + HumanoidRootPart).
--   - Đi theo đường (PathfindingService): tự tính lại đường khi bị chặn hoặc kẹt, kẹt nhiều lần thì
--     dịch chuyển qua chỗ kẹt (D1.1).
--   - Mắt: nón nhìn (tầm, góc trong Config) + raycast không bị che; tầm nhân Detection.Multiplier.
--     Tai: nghe NoiseService.Heard trong bán kính tiếng ồn, đang đứng yên thì quay về phía tiếng (D1.3).
-- Chưa có: tuần tra, dí, bắt, chế độ Alarm/Siren (các bước sau của D1).
-- Lệnh debug: /debug monster spawn [kind] | goto [tên người chơi] | noise [bán kính] | stop | list | clear
-- Vẽ debug: /debug draw path on (đường đi), /debug draw vision on (nón nhìn: xanh = chưa thấy, đỏ = thấy),
--           /debug draw hearing on (tiếng ồn quái nghe được)
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

local MonsterAI = {}

MonsterAI.ChaseStarted = Signal.new() :: Signal.Signal<Model, Player>
MonsterAI.ChaseEnded = Signal.new() :: Signal.Signal<Model>
MonsterAI.Caught = Signal.new() :: Signal.Signal<Model, Player>

local TEMPLATE_FOLDER = "Monsters" -- ServerStorage/Monsters/<kind>
local PROGRESS_DISTANCE = 0.5 -- nhích ít hơn bấy nhiêu stud thì tính là đứng yên
local GROUND_PROBE = 12 -- tìm sàn bên dưới đích trong bấy nhiêu stud
local GOAL_RETRIES = 8 -- số điểm thử quanh đích khi không tới thẳng được
local GOAL_RETRY_RADIUS = 3 -- stud
local CLEARANCE_FACTOR = 0.8 -- bán kính kiểm tra cạ tường = AgentRadius × số này
local JUMP_TRIGGER_DISTANCE = 3 -- cách chỗ cần nhảy bấy nhiêu stud thì nhảy
local VISION_COLOR = Color3.fromRGB(80, 220, 120)
local SEEN_COLOR = Color3.fromRGB(255, 60, 60)
local PATH_COLOR = Color3.fromRGB(80, 160, 255)
local HEAR_COLOR = Color3.fromRGB(255, 170, 0)

type Monster = {
	model: Model,
	kind: string,
	humanoid: Humanoid,
	root: BasePart,
	eyeHeight: number, -- mắt cao hơn HumanoidRootPart bấy nhiêu stud
	path: Path, -- đi bộ thường
	jumpPath: Path, -- cho phép nhảy: bậc cao (bục giảng ~1,2 stud), thang mà navmesh không nhận
	goal: Vector3?,
	waypoints: { PathWaypoint },
	index: number,
	computing: number, -- tăng mỗi lần tính đường; kết quả cũ hơn thì bỏ
	lastProgressPos: Vector3,
	stuckTime: number,
	stuckCount: number,
	moveDir: Vector3?, -- hướng đang đi (đã làm mượt), nil khi đứng yên
	approachIndex: number, -- waypoint đang theo dõi xem có lại gần được không
	approachBest: number,
	approachTime: number,
	seen: Player?,
}

local services: { [string]: any } = {}
local monsters: { [Model]: Monster } = {}
local mode: Types.MonsterMode = "Normal"

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function nearestMonster(pos: Vector3): Monster?
	local best: Monster? = nil
	local bestDistance = math.huge
	for _, monster in monsters do
		local distance = (monster.root.Position - pos).Magnitude
		if distance < bestDistance then
			best, bestDistance = monster, distance
		end
	end
	return best
end

-- Di chuyển

local function stop(monster: Monster)
	monster.goal = nil
	monster.waypoints = {}
	monster.index = 0
	monster.computing += 1
	monster.moveDir = nil
	monster.humanoid:Move(Vector3.zero)
end

local function drawPath(monster: Monster)
	local DebugDraw = services.DebugDraw
	if not DebugDraw.IsOn("path") then
		return
	end
	local previous = monster.root.Position
	for _, waypoint in monster.waypoints do
		DebugDraw.Line("path", previous, waypoint.Position, PATH_COLOR, 5)
		DebugDraw.Sphere("path", waypoint.Position, 0.4, PATH_COLOR, 5)
		previous = waypoint.Position
	end
end

-- Hạ điểm xuống mặt sàn bên dưới (đích cao hơn sàn, ví dụ HumanoidRootPart, thì Pathfinding báo NoPath)
local function groundBelow(pos: Vector3): Vector3
	local exclude: { Instance } = {}
	for model in monsters do
		table.insert(exclude, model)
	end
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	local hit = workspace:Raycast(pos, Vector3.new(0, -GROUND_PROBE, 0), params)
	return if hit then hit.Position else pos
end

-- Đường có nhảy chỉ để leo bậc thấp (bục giảng). Không cho nhảy từ ban công, mép tầng xuống:
-- quái phải đi cầu thang như người.
local lastBigDrop: Vector3? = nil -- chỗ nhảy xuống cao vừa bị bỏ, để báo trong Output

local function hasBigDrop(path: Path): boolean
	local waypoints = path:GetWaypoints()
	for i = 2, #waypoints do
		local drop = waypoints[i - 1].Position.Y - waypoints[i].Position.Y
		if drop > Config.Monster.MaxDropHeight then
			lastBigDrop = waypoints[i - 1].Position
			return true
		end
	end
	return false
end

-- Tính đường tới goal (yield). Kết quả của lần tính cũ hơn bị bỏ qua.
local function computePath(monster: Monster)
	local goal = monster.goal
	if goal == nil then
		return
	end
	monster.computing += 1
	local token = monster.computing
	local m = Config.Monster
	lastBigDrop = nil
	-- Đích trùng chỗ có người đứng (nhân vật là vật cản) thì NoPath: thử thêm vài điểm quanh đích.
	-- Đi bộ thường không ra đường thì thử đường có nhảy.
	local found: Path? = nil
	for _, path in { monster.path, monster.jumpPath } do
		for i = 0, GOAL_RETRIES do
			local target = goal
			if i > 0 then
				local angle = 2 * math.pi * i / GOAL_RETRIES
				target = groundBelow(goal + Vector3.new(math.cos(angle) * GOAL_RETRY_RADIUS, 2, math.sin(angle) * GOAL_RETRY_RADIUS))
			end
			local ok = pcall(function()
				path:ComputeAsync(monster.root.Position, target)
			end)
			if token ~= monster.computing or monster.goal ~= goal then
				return -- đã có lệnh mới trong lúc chờ
			end
			if ok and path.Status == Enum.PathStatus.Success and not hasBigDrop(path) then
				found = path
				break
			end
		end
		if found then
			break
		end
	end
	if found == nil then
		local reason = if lastBigDrop
			then ` (chỉ có đường phải nhảy xuống cao hơn {m.MaxDropHeight} stud ở gần {lastBigDrop}: thang ở đó chưa đi được)`
			else ""
		warn(`[MonsterAI] {monster.model.Name} không tìm được đường tới {goal}{reason}`)
		stop(monster)
		return
	end
	monster.waypoints = found:GetWaypoints()
	monster.index = if #monster.waypoints > 1 then 2 else 1 -- waypoint 1 là chỗ đang đứng
	monster.lastProgressPos = monster.root.Position
	monster.stuckTime = 0
	monster.approachIndex = 0
	drawPath(monster)
end

-- Kẹt: tính lại đường; kẹt quá StuckRetries lần thì dịch chuyển tới waypoint đang nhắm
local function onStuck(monster: Monster)
	monster.stuckCount += 1
	monster.stuckTime = 0
	local waypoint = monster.waypoints[monster.index]
	if monster.stuckCount > Config.Monster.StuckRetries and waypoint then
		warn(`[MonsterAI] {monster.model.Name} kẹt ở {monster.root.Position}, dịch chuyển qua`)
		monster.model:PivotTo(CFrame.new(waypoint.Position + Vector3.new(0, monster.humanoid.HipHeight + monster.root.Size.Y / 2, 0))
			* monster.root.CFrame.Rotation)
		monster.stuckCount = 0
		monster.index += 1
	else
		task.spawn(computePath, monster)
	end
end

-- Thân quái đi thẳng tới điểm này (ở độ cao ngang hông) có bị tường, góc cột chắn không
local function clearTo(monster: Monster, point: Vector3): boolean
	local from = monster.root.Position
	local to = Vector3.new(point.X, from.Y, point.Z)
	local direction = to - from
	if direction.Magnitude < 0.1 then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = {}
	for model in monsters do
		table.insert(exclude, model)
	end
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	params.FilterDescendantsInstances = exclude
	return workspace:Spherecast(from, Config.Monster.AgentRadius * CLEARANCE_FACTOR, direction, params) == nil
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- Mỗi frame: nhắm điểm phía trước trên đường (cách LookAheadDistance), đi bằng Humanoid:Move và
-- xoay hướng dần theo TurnSpeed, nên không khựng ở từng waypoint và rẽ mượt.
local function stepMovement(monster: Monster, dt: number)
	if monster.goal == nil or #monster.waypoints == 0 then
		return
	end
	local m = Config.Monster
	local pos = monster.root.Position
	local waypoints = monster.waypoints
	local last = #waypoints

	-- Bỏ qua các waypoint đã ở trong tầm nhìn trước (cùng tầng)
	while monster.index < last do
		local waypoint = waypoints[monster.index]
		if waypoint.Action == Enum.PathWaypointAction.Jump
			or flatDistance(waypoint.Position, pos) > m.LookAheadDistance
			or math.abs(waypoint.Position.Y - pos.Y) > m.AgentHeight
			or not clearTo(monster, waypoints[monster.index + 1].Position) then
			break -- chưa tới gần, hoặc nhắm tắt sang điểm sau sẽ cạ góc tường
		end
		monster.index += 1
	end

	local target = waypoints[monster.index]
	if monster.index == last and flatDistance(target.Position, pos) <= m.ArriveDistance then
		stop(monster) -- tới nơi
		return
	end
	local toTarget = flatDistance(target.Position, pos)
	if target.Action == Enum.PathWaypointAction.Jump and toTarget <= JUMP_TRIGGER_DISTANCE then
		monster.humanoid.Jump = true -- nhảy sớm một chút để không đâm vào bậc
		if toTarget <= m.ArriveDistance + 1 then
			monster.index = math.min(monster.index + 1, last)
		end
	end

	-- Hướng muốn đi, xoay dần từ hướng cũ (tối đa TurnSpeed độ/giây).
	-- Gần điểm nhắm (trong 2 lần bán kính quay) thì quay thẳng, nếu không quái đi vòng quanh điểm mà không tới được.
	local turnRadius = monster.humanoid.WalkSpeed / math.rad(m.TurnSpeed)
	local offset = target.Position - pos
	local wanted = Vector3.new(offset.X, 0, offset.Z)
	if wanted.Magnitude > 0.01 then
		wanted = wanted.Unit
		local current = monster.moveDir
		if current and toTarget > turnRadius * 2 then
			local angle = math.acos(math.clamp(current:Dot(wanted), -1, 1))
			local maxStep = math.rad(m.TurnSpeed) * dt
			if angle > maxStep then
				-- Quay current về phía wanted một góc maxStep quanh trục đứng
				local sign = if current:Cross(wanted).Y >= 0 then 1 else -1
				wanted = CFrame.fromAxisAngle(Vector3.yAxis, sign * maxStep):VectorToWorldSpace(current)
			end
		end
		monster.moveDir = wanted
		monster.humanoid:Move(wanted)
	end

	-- Phát hiện kẹt: đứng yên một chỗ, hoặc vẫn chạy nhưng không lại gần được điểm nhắm (đi vòng vòng)
	if (pos - monster.lastProgressPos).Magnitude >= PROGRESS_DISTANCE then
		monster.lastProgressPos = pos
		monster.stuckTime = 0
	else
		monster.stuckTime += dt
		if monster.stuckTime >= m.StuckSeconds then
			onStuck(monster)
			return
		end
	end
	if monster.approachIndex ~= monster.index then
		monster.approachIndex = monster.index
		monster.approachBest = toTarget
		monster.approachTime = 0
		monster.stuckCount = 0
	elseif toTarget < monster.approachBest - PROGRESS_DISTANCE then
		monster.approachBest = toTarget
		monster.approachTime = 0
	else
		monster.approachTime += dt
		if monster.approachTime >= m.StuckSeconds * 2 then
			monster.approachTime = 0
			onStuck(monster)
		end
	end
end

-- Cho quái đi tới một điểm theo đường tính sẵn. Gọi lại khi đang đi thì đổi đích.
function MonsterAI.MoveTo(model: Model, goal: Vector3)
	local monster = monsters[model]
	if monster == nil then
		return
	end
	monster.goal = groundBelow(goal)
	monster.stuckCount = 0
	task.spawn(computePath, monster)
end

-- Mắt và tai

-- Người chơi gần nhất mà quái đang thấy, hoặc nil
local function look(monster: Monster): Player?
	local m = Config.Monster
	local eye = monster.root.Position + Vector3.new(0, monster.eyeHeight, 0)
	local forward = monster.root.CFrame.LookVector
	local minDot = math.cos(math.rad(m.SightAngle / 2))

	local exclude: { Instance } = {}
	for model in monsters do
		table.insert(exclude, model)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude

	local best: Player? = nil
	local bestDistance = math.huge
	for _, p in Players:GetPlayers() do
		local character = p.Character
		local root = rootOf(p)
		if character and root and services.PlayerState.Get(p) == "Alive" then
			local head = character:FindFirstChild("Head")
			local target = if head and head:IsA("BasePart") then head.Position else root.Position
			local toTarget = target - eye
			local distance = toTarget.Magnitude
			local range = m.SightRange * services.Detection.Multiplier(monster.model, p)
			if distance <= range and distance < bestDistance and forward:Dot(toTarget.Unit) >= minDot then
				local hit = workspace:Raycast(eye, toTarget, params)
				if hit == nil or hit.Instance:IsDescendantOf(character) then
					best, bestDistance = p, distance
				end
			end
		end
	end

	services.DebugDraw.Cone("vision", eye, forward, m.SightAngle, m.SightRange,
		if best then SEEN_COLOR else VISION_COLOR, m.SenseSeconds + 0.05)
	return best
end

local function onHeard(pos: Vector3, radius: number, source: string)
	for _, monster in monsters do
		local root = monster.root
		if (pos - root.Position).Magnitude <= radius then
			services.DebugDraw.Line("hearing", root.Position, pos, HEAR_COLOR, 2)
			if monster.goal == nil then
				-- Đang đứng yên: quay mặt về phía tiếng (giữ nguyên độ cao)
				local flat = Vector3.new(pos.X, root.Position.Y, pos.Z)
				if (flat - root.Position).Magnitude > 0.1 then
					monster.model:PivotTo(CFrame.lookAt(root.Position, flat))
				end
			end
			if services.DebugDraw.IsOn("hearing") then
				print(`[MonsterAI] {monster.model.Name} nghe "{source}" cách {math.floor((pos - root.Position).Magnitude)} stud`)
			end
		end
	end
end

-- Spawn

local function register(model: Model, kind: string): Monster?
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or root == nil or not root:IsA("BasePart") then
		warn(`[MonsterAI] Model {model:GetFullName()} thiếu Humanoid hoặc HumanoidRootPart`)
		return nil
	end
	if math.abs(model:GetScale() - 1) > 0.01 then
		-- Model:ScaleTo thu nhỏ cả lực Humanoid: quái tăng/giảm tốc rất chậm, trượt như trên băng
		warn(`[MonsterAI] {model.Name} có Scale = {model:GetScale()}: nên bọc lại vào Model mới (Scale 1) sau khi thu nhỏ`)
	end
	local cframe, size = model:GetBoundingBox()
	local top = cframe.Position.Y + size.Y / 2
	local m = Config.Monster
	local monster: Monster = {
		model = model,
		kind = kind,
		humanoid = humanoid,
		root = root,
		eyeHeight = math.max(top - 0.4 - root.Position.Y, 0),
		path = PathfindingService:CreatePath({
			AgentRadius = m.AgentRadius,
			AgentHeight = m.AgentHeight,
			AgentCanJump = false,
			WaypointSpacing = m.WaypointSpacing,
		}),
		jumpPath = PathfindingService:CreatePath({
			AgentRadius = m.AgentRadius,
			AgentHeight = m.AgentHeight,
			AgentCanJump = true,
			WaypointSpacing = m.WaypointSpacing,
		}),
		goal = nil,
		waypoints = {},
		index = 0,
		computing = 0,
		lastProgressPos = root.Position,
		stuckTime = 0,
		stuckCount = 0,
		moveDir = nil,
		approachIndex = 0,
		approachBest = math.huge,
		approachTime = 0,
		seen = nil,
	}
	for _, path in { monster.path, monster.jumpPath } do
		path.Blocked:Connect(function(blockedIndex: number)
			if monster.goal and blockedIndex >= monster.index then
				task.spawn(computePath, monster)
			end
		end)
	end
	humanoid.WalkSpeed = m.PatrolSpeed
	model:SetAttribute("Kind", kind)
	monsters[model] = monster
	model.Destroying:Connect(function()
		monsters[model] = nil
	end)
	return monster
end

local function spawnAt(kind: string, cframe: CFrame): Model?
	local folder = ServerStorage:FindFirstChild(TEMPLATE_FOLDER)
	local template = folder and folder:FindFirstChild(kind)
	if template == nil or not template:IsA("Model") then
		warn(`[MonsterAI] Không có model mẫu ServerStorage/{TEMPLATE_FOLDER}/{kind}`)
		return nil
	end
	local model = template:Clone()
	model:PivotTo(cframe)
	model.Parent = workspace
	local monster = register(model, kind)
	if monster == nil then
		model:Destroy()
		return nil
	end
	monster.root:SetNetworkOwner(nil) -- server lo vật lý, quái không giật trên máy người chơi
	return model
end

-- Tạo quái ở điểm tuần tra đầu tiên (Order nhỏ nhất) của khu `zone`
function MonsterAI.Spawn(kind: string, zone: number): Model?
	local first: BasePart? = nil
	local firstOrder = math.huge
	for _, point in services.WorldService.Tagged("PatrolZone") do
		local order = point:GetAttribute("Order")
		if point:IsA("BasePart") and point:GetAttribute("Zone") == zone
			and typeof(order) == "number" and order < firstOrder then
			first, firstOrder = point, order
		end
	end
	if first == nil then
		warn(`[MonsterAI] Khu {zone} không có PatrolZone để đặt {kind}`)
		return nil
	end
	return spawnAt(kind, CFrame.new(first.Position + Vector3.new(0, 4, 0)))
end

function MonsterAI.All(): { Model }
	local list = {}
	for model in monsters do
		table.insert(list, model)
	end
	return list
end

function MonsterAI.SetMode(newMode: Types.MonsterMode)
	mode = newMode
end

function MonsterAI.Stun(monster: Model, sec: number) end

-- Lệnh debug

local function monsterCommand(p: Player, action: string?, arg: string?)
	local root = rootOf(p)
	if action == "spawn" then
		if root == nil then
			return
		end
		local kind = arg or "Guard"
		local model = spawnAt(kind, root.CFrame * CFrame.new(0, 2, -10) * CFrame.Angles(0, math.pi, 0))
		print(`[Debug] {if model then "Đã tạo" else "Không tạo được"} {kind}`)
	elseif action == "goto" then
		local target = p
		if arg then
			for _, other in Players:GetPlayers() do
				if string.lower(other.Name):find(string.lower(arg), 1, true) then
					target = other
				end
			end
		end
		local targetRoot = rootOf(target)
		local monster = targetRoot and nearestMonster(targetRoot.Position)
		if targetRoot and monster then
			MonsterAI.MoveTo(monster.model, targetRoot.Position)
			print(`[Debug] {monster.model.Name} đi tới chỗ {target.Name} đang đứng`)
		else
			print("[Debug] Chưa có quái (dùng /debug monster spawn)")
		end
	elseif action == "noise" then
		if root then
			services.NoiseService.Emit(root.Position, tonumber(arg) or 25, "debug")
		end
	elseif action == "stop" then
		for _, monster in monsters do
			stop(monster)
		end
	elseif action == "clear" then
		for model in monsters do
			model:Destroy()
		end
	else
		print(`[Debug] {#MonsterAI.All()} quái · chế độ {mode}`)
		for _, monster in monsters do
			print(
				`[Debug]   {monster.model.Name} ({monster.kind}) ở {monster.root.Position} · `
					.. `{if monster.goal then `đang đi, waypoint {monster.index}/{#monster.waypoints}` else "đứng yên"} · `
					.. `thấy: {if monster.seen then monster.seen.Name else "không"}`
			)
		end
	end
end

function MonsterAI.Init(s: { [string]: any })
	services = s
end

function MonsterAI.Start()
	services.NoiseService.Heard:Connect(onHeard)
	services.DebugService.Register("monster", monsterCommand)

	local senseTimer = 0
	RunService.Heartbeat:Connect(function(dt: number)
		senseTimer += dt
		for _, monster in monsters do
			stepMovement(monster, dt)
		end
		if senseTimer >= Config.Monster.SenseSeconds then
			senseTimer = 0
			for _, monster in monsters do
				monster.seen = look(monster)
			end
		end
	end)
end

return MonsterAI
