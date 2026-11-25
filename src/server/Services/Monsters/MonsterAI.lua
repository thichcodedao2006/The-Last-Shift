--!strict
-- Services/Monsters/MonsterAI (cụm K5 Quái vật)
-- Khung chung cho mọi loại quái (Roadmap D1). Hiện có:
--   - Spawn: nhân bản model mẫu ServerStorage/Monsters/<kind> (Model có Humanoid + HumanoidRootPart).
--   - Đi theo đường (PathfindingService): tự tính lại đường khi bị chặn hoặc kẹt, kẹt nhiều lần thì
--     dịch chuyển qua chỗ kẹt (D1.1).
--   - Mắt: nón nhìn (tầm, góc trong Config) + raycast không bị che; tầm nhân Detection.Multiplier.
--     Tai: nghe NoiseService.Heard trong bán kính tiếng ồn, đang đứng yên thì quay về phía tiếng (D1.3).
-- 		Quái di chuyển theo PatrolZone, khi nghe Emit tiếng ồn thì lại vị trí đó, nhìn quanh rồi quay lại điểm tuyến
--   - Dí (D1.7): tăng tốc PatrolSpeed → ChaseSpeed trong ChaseRampSeconds; ghi ChasedBy (mã quái) lên người
--     bị dí, chập đèn pin người đó lúc bắt đầu dí; mất dấu sau LoseTrackSeconds.
--   - Yên CooldownSeconds sau mỗi lần bắt hoặc mất dấu: bỏ qua mắt và tai (D1.5).
--   - Chỗ trốn (D1.6): tủ đã đóng thì không thấy; thấy người chui vào gầm giường/buồng vệ sinh thì tới lục
--     SearchSeconds rồi bỏ đi. Chỗ trốn chưa khuất (cửa còn hở) thì thấy như thường.
--   - Cửa (D1.8): gặp cửa đóng trên đường thì DoorService.Breach (BreachSeconds) rồi đi tiếp; cửa khóa thì
--     Pathfinding đi vòng. Không vào khu an toàn (WorldService.IsSafe), người trốn vào đó thì bỏ dí.
--   - Bắt (D1.9): không bắt người nằm bò hoặc đang miễn nhiễm (KnockdownService.IsImmune).
--   - SetMode: Normal; Alarm/Siren = mọi quái biết chỗ người gần nhất (ngoài khu an toàn) và dí luôn;
--     Suppressed = cất quái vào ServerStorage, đổi chế độ khác thì đưa lại chỗ cũ. Stun(monster, sec): đứng im.
--   - Hunt(monster, p, lunge): cho quái dí ngay một người (hành vi riêng của từng loại quái gọi, vd GuardAI).
-- Lệnh debug: /debug monster spawn [kind] | goto [tên người chơi] | noise [bán kính] | stop | list | state | clear
--             | freeze [giây] | off | on | mode <Normal|Alarm|Siren|Suppressed> | perf
-- Vẽ debug: /debug draw path on (đường đi), /debug draw vision on (nón nhìn: xanh = chưa thấy, đỏ = thấy),
--           /debug draw hearing on (tiếng ồn quái nghe được)
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

local MonsterAI = {}

MonsterAI.ChaseStarted = Signal.new() :: Signal.Signal<Model, Player>
MonsterAI.ChaseEnded = Signal.new() :: Signal.Signal<Model>
MonsterAI.Caught = Signal.new() :: Signal.Signal<Model, Player>

local TEMPLATE_FOLDER = "Monsters" -- ServerStorage/Monsters/<kind>
local PATROL_TAG = "PatrolZone"
local SPAWN_LIFT = 4 -- đặt quái cao hơn điểm tuần tra bấy nhiêu stud rồi để rơi xuống sàn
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
local ROUTE_COLOR = Color3.fromRGB(200, 120, 255)
local LOOK_AROUND_ANGLE = 75 -- độ: lúc tìm, quay sang mỗi bên bấy nhiêu
local LOOK_AROUND_PERIOD = 3 -- giây cho một lượt quay trái → phải → về giữa
local NOISE_STOP_DISTANCE = 4 -- stud: cách chỗ ồn bấy nhiêu là đủ, dừng lại nhìn quanh
local DIRECT_MAX_STEP = 2 -- stud: dí thẳng chỉ khi sàn dọc đường không cao/thấp hơn bấy nhiêu
local DIRECT_SAMPLE = 3 -- stud: khoảng cách giữa các điểm dò sàn khi dí thẳng
local ROUTE_DRAW_SECONDS = 1 -- /debug draw route on: vẽ lại tuyến mỗi bấy nhiêu giây
local LEAVE_STEP_AWAY = 8 -- stud: bắt xong thì lùi thẳng ra xa người bị bắt bấy nhiêu rồi mới tìm đường
local DOOR_PROBE_DISTANCE = 3 -- stud: dò cửa đóng phía trước trong khoảng này
local SAW_HIDE_SECONDS = 1 -- thấy người trong bấy nhiêu giây trước lúc họ khuất vào chỗ trốn thì tính là thấy chui vào
-- Gặp cửa khóa thì bỏ đích hiện tại (đi tuần: sang điểm kế). Cánh cửa mỏng nên Pathfinding vẫn có thể
-- vẽ đường xuyên qua cửa khóa; nhớ cửa này một lúc để không lặp lại phá cửa liên tục.
local LOCKED_DOOR_MEMORY = 10
local BREACH_REPATH_DELAY = 0.4 -- giây: phá cửa xong chờ bấy nhiêu rồi tính lại đường (cánh mở chắn đường cũ)
local DEBUG_SPAWN_DISTANCE = 25 -- /debug monster spawn: đặt quái trước mặt người gõ bấy nhiêu stud
local SUPPRESSED_FOLDER = "MonstersSuppressed" -- ServerStorage: chỗ cất quái lúc Suppressed
local PERF_WINDOW = 5 -- giây: /debug monster perf tính trung bình trong khoảng này
local SIGHT_MAX_HOPS = 8 -- số vật nhìn xuyên tối đa trên một tia
local SAFE_WARN_SECONDS = 5 -- in cảnh báo "mép khu an toàn" tối đa mỗi bấy nhiêu giây cho mỗi quái
local SPEED_SLACK = 2 -- stud/giây: tốc độ đặt cho quái không vượt tốc độ thật quá bấy nhiêu (dừng, kẹt thì tăng tốc lại từ đầu)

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
	state: Types.MonsterState,
	stateSince: number, -- os.clock() lúc vào trạng thái hiện tại
	route: { Vector3 }, -- các điểm tuần tra, đã sắp theo Order
	routeIndex: number,
	target: Player?, -- người đang bị dí
	lastSeenPos: Vector3?,
	lastSeenAt: number,
	noisePos: Vector3?, -- tiếng ồn mới nghe, think() sẽ xử lý
	quietUntil: number, -- trước mốc này quái bỏ qua mắt và tai
	quietAfterSearch: boolean, -- mất dấu: lục (nhìn quanh) xong mới bắt đầu yên CooldownSeconds
	searchUntil: number, -- Suspicious: os.clock() lúc hết nhìn quanh; 0 = chưa bắt đầu nhìn quanh
	searchYaw: number, -- hướng (radian quanh trục đứng) lúc bắt đầu nhìn quanh
	rejoin: boolean, -- lần Patrol tới đi về điểm tuyến gần nhất thay vì điểm kế
	chaseGoal: Vector3?, -- Chase: chỗ đã gửi MoveTo lần gần nhất
	repathAt: number, -- Chase: trước mốc này không tính lại đường
	chaseStartedAt: number, -- os.clock() lúc bắt đầu dí, để tăng tốc dần
	speed: number, -- WalkSpeed đang đặt, tăng dần đều (stepSpeed)
	lunging: boolean, -- Hunt lunge: tăng tốc theo StartAcceleration thẳng tới ChaseSpeed
	lastSeenPlayer: Player?, -- người thấy gần nhất (kể cả khi không dí)
	stunnedUntil: number, -- Stun: trước mốc này đứng im
	breaching: boolean, -- đang phá cửa (DoorService.Breach đang chờ)
	held: boolean,
	lockedDoor: Instance?, -- cửa khóa vừa gặp (phá không được); nhớ LOCKED_DOOR_MEMORY giây để không phá lại
	lockedDoorAt: number,
	suppressedAt: CFrame?, -- Suppressed: chỗ đứng lúc bị cất
	safeWarnAt: number, -- os.clock() lần cuối in cảnh báo "mép khu an toàn" (tránh in mỗi frame)
}

local services: { [string]: any } = {}
local monsters: { [Model]: Monster } = {}
export type Behavior = {
	roam: ((Model) -> Vector3?)?,
	beforeDoor: ((Model, Instance) -> number)?,
}
local behaviors: { [string]: Behavior } = {}
local mode: Types.MonsterMode = "Normal"
local scaring: { [Player]: boolean } = {} -- đang trong cảnh bị bắt (CatchScareSeconds): quái khác không bắt lại
local aiEnabled = true -- /debug monster off: mọi quái đứng im, bỏ qua mắt và tai
local perf = { frames = 0, frameTime = 0, frameMax = 0, senseTicks = 0, senseTime = 0, since = os.clock() }
local chaseDirect: (Monster, Vector3) -> boolean -- khai báo trước cho chase(), gán ở phần Di chuyển
local setSuppressed: (Monster, boolean) -> () -- khai báo trước cho spawnAt(), gán ở phần Suppressed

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

local function setState(monster: Monster, state: Types.MonsterState)
	if monster.state == state then
		return
	end
	print(`[MonsterAI] {monster.model.Name}: {monster.state} → {state}`)
	monster.state = state
	monster.stateSince = os.clock()
	monster.model:SetAttribute("AIState", state)
end

-- Tuyến tuần tra

local function currentNight(): number
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	local night = nightState and nightState:GetAttribute("Night")
	return if typeof(night) == "number" then night else Config.Dev.Night
end

-- Dem dạng "1,2,3". Điểm không có Dem thì coi như chạy mọi đêm.
local function runsOnNight(point: Instance, night: number): boolean
	local dem = point:GetAttribute("Dem")
	if dem == nil then
		return true
	end
	for token in string.gmatch(tostring(dem), "[^,%s]+") do
		if tonumber(token) == night then
			return true
		end
	end
	return false
end

type Route = { name: string, points: { Vector3 } }

-- Các tuyến chạy đêm `night` trong khu `zone` (mỗi tuyến đã sắp theo Order), sắp theo tên.
-- Không tuyến nào hợp đêm thì dùng tạm các tuyến khác của khu. Chỉ đọc điểm nằm trong Workspace
-- (bản sao lưu cất trong ServerStorage còn tag PatrolZone thì bỏ qua).
local function routesOf(zone: number, night: number): { Route }
	local matching: { [string]: { BasePart } } = {}
	local others: { [string]: { BasePart } } = {}
	for _, point in services.WorldService.Tagged(PATROL_TAG) do
		if point:IsA("BasePart") and point:IsDescendantOf(workspace) and point:GetAttribute("Zone") == zone
			and typeof(point:GetAttribute("Order")) == "number" then
			local route = point:GetAttribute("Route")
			local name = if typeof(route) == "string" then route else `Khu{zone}`
			local bucket = if runsOnNight(point, night) then matching else others
			bucket[name] = bucket[name] or {}
			table.insert(bucket[name], point :: BasePart)
		end
	end
	local pool = matching
	if next(matching) == nil then
		if next(others) == nil then
			return {}
		end
		warn(`[MonsterAI] Khu {zone} không có tuyến cho đêm {night}, dùng tạm tuyến khác`)
		pool = others
	end
	local list: { Route } = {}
	for name, points in pool do
		table.sort(points, function(a, b)
			return (a:GetAttribute("Order") :: number) < (b:GetAttribute("Order") :: number)
		end)
		local positions = {}
		for _, point in points do
			table.insert(positions, point.Position)
		end
		table.insert(list, { name = name, points = positions })
	end
	table.sort(list, function(a, b)
		return a.name < b.name
	end)
	return list
end

-- Số quái đang chạy tuyến `name`
local function routeUsers(name: string): number
	local count = 0
	for model in monsters do
		if model:GetAttribute("Route") == name then
			count += 1
		end
	end
	return count
end

-- Chọn tuyến cho một con quái mới trong khu: tuyến ít quái nhất (khu có 2 tuyến thì 2 con chia nhau);
-- hòa thì lấy tuyến có điểm gần `near` nhất, không có `near` thì theo tên.
local function pickRoute(zone: number, near: Vector3?): Route?
	local best: Route? = nil
	local bestUsers, bestDistance = math.huge, math.huge
	for _, route in routesOf(zone, currentNight()) do
		local users = routeUsers(route.name)
		local distance = 0
		if near then
			distance = math.huge
			for _, point in route.points do
				distance = math.min(distance, (point - near).Magnitude)
			end
		end
		if users < bestUsers or (users == bestUsers and distance < bestDistance) then
			best, bestUsers, bestDistance = route, users, distance
		end
	end
	return best
end

-- Khu của điểm tuần tra gần nhất (dùng khi spawn bằng lệnh debug, không biết khu)
local function zoneNear(pos: Vector3): number?
	local best: number? = nil
	local bestDistance = math.huge
	for _, point in services.WorldService.Tagged(PATROL_TAG) do
		local zone = point:GetAttribute("Zone")
		if point:IsA("BasePart") and typeof(zone) == "number" then
			local distance = (point.Position - pos).Magnitude
			if distance < bestDistance then
				best, bestDistance = zone, distance
			end
		end
	end
	return best
end

-- Chỉ số điểm tuyến gần quái nhất (0 nếu chưa có tuyến). Phần 3 và 5 dùng lại để về tuyến.
local function nearestRouteIndex(monster: Monster): number
	local best = 0
	local bestDistance = math.huge
	for i, point in monster.route do
		local distance = (point - monster.root.Position).Magnitude
		if distance < bestDistance then
			best, bestDistance = i, distance
		end
	end
	return best
end

-- Điểm tuyến cho Leave (0 nếu chưa có tuyến): xa chỗ bắt nhất, ưu tiên điểm nằm phía sau lưng quái
-- (ngược hướng người vừa bị bắt) để đường đi không vòng qua người đó. Không có thì lấy điểm xa nhất.
local function leaveRouteIndex(monster: Monster, catchPos: Vector3): number
	local here = monster.root.Position
	local away = Vector3.new(here.X - catchPos.X, 0, here.Z - catchPos.Z)
	away = if away.Magnitude > 0.01 then away.Unit else -monster.root.CFrame.LookVector
	local best, bestDistance = 0, -1
	local farthest, farthestDistance = 0, -1
	for i, point in monster.route do
		local distance = (point - catchPos).Magnitude
		if distance > farthestDistance then
			farthest, farthestDistance = i, distance
		end
		local dir = Vector3.new(point.X - here.X, 0, point.Z - here.Z)
		if distance > bestDistance and dir.Magnitude > 0.01 and dir.Unit:Dot(away) > 0 then
			best, bestDistance = i, distance
		end
	end
	return if best > 0 then best else farthest
end

local function assignRoute(monster: Monster, zone: number, chosen: Route?)
	local picked = chosen or pickRoute(zone, monster.root.Position)
	local route = if picked then picked.points else {}
	local name = if picked then picked.name else nil
	monster.route = route
	-- routeIndex là điểm vừa tới; đặt ngay trước điểm gần nhất để bước Patrol đầu tiên đi tới điểm đó
	monster.routeIndex = math.max(nearestRouteIndex(monster) - 1, 0)
	monster.model:SetAttribute("Route", name)
	print(`[MonsterAI] {monster.model.Name} tuần tra tuyến {name or "(không có)"} · {#route} điểm`)
end


-- Trạng thái

local function patrol(monster: Monster)
	local behavior = behaviors[monster.kind]
	if behavior and behavior.roam then
		if monster.goal == nil then
			local goal = behavior.roam(monster.model)
			if goal then
				MonsterAI.MoveTo(monster.model, goal)
			end
		end
		return
	end
	local route = monster.route
	if #route == 0 or monster.goal ~= nil then
		return -- chưa có tuyến, hoặc đang đi
	end
		if monster.rejoin then
		-- vừa rời tuyến (đi xem tiếng ồn, lệnh goto): về điểm gần nhất, không quay lại điểm kế cũ
		monster.rejoin = false
		monster.routeIndex = math.max(nearestRouteIndex(monster) - 1, 0)
	end
	monster.routeIndex = monster.routeIndex % #route + 1 -- quay vòng về điểm 1 sau điểm cuối
	MonsterAI.MoveTo(monster.model, route[monster.routeIndex])
end

-- Nghe ồn: tới chỗ ồn. Đang tới hoặc đang nhìn quanh mà có tiếng mới thì đổi đích.
local function investigate(monster: Monster)
	local noise = monster.noisePos :: Vector3
	monster.noisePos = nil
	monster.searchUntil = 0
	setState(monster, "Suspicious")
	MonsterAI.MoveTo(monster.model, noise)
end

local function suspicious(monster: Monster)
	if monster.noisePos then
		investigate(monster)
	elseif monster.goal ~= nil then
		-- Đang tới chỗ ồn. Gần đủ thì dừng: chỗ ồn thường là chỗ người chơi đứng,
		-- cố đi tới đúng điểm thì quái ủi vào người (leo lên người, kẹt mấy giây).
		local offset = monster.goal - monster.root.Position
		if Vector3.new(offset.X, 0, offset.Z).Magnitude <= NOISE_STOP_DISTANCE then
			stop(monster)
		end
	elseif monster.searchUntil == 0 then
		-- tới nơi (hoặc không tìm được đường tới đó): nhìn quanh, bắt đầu từ hướng đang nhìn
		local look = monster.root.CFrame.LookVector
		monster.searchYaw = math.atan2(-look.X, -look.Z)
		monster.searchUntil = os.clock() + Config.Monster.SearchSeconds
	elseif os.clock() >= monster.searchUntil then
		monster.searchUntil = 0
		if monster.quietAfterSearch then
			-- lục xong chỗ mất dấu: giờ mới yên, để quái không quay lại dí ngay người vừa thoát
			monster.quietAfterSearch = false
			monster.quietUntil = os.clock() + Config.Monster.CooldownSeconds
		end
		monster.rejoin = true
		setState(monster, "Patrol")
		patrol(monster)
	end
end


-- Dí

-- ChasedBy trên người chơi: mã quái đang dí họ, "" nếu không quái nào dí (docs/contracts.md)
local function refreshChasedBy(p: Player)
	for _, monster in monsters do
		if monster.target == p then
			p:SetAttribute("ChasedBy", monster.kind)
			return
		end
	end
	p:SetAttribute("ChasedBy", "")
end

local function startChase(monster: Monster, p: Player)
	local previous = monster.target
	if previous == p then
		return
	end
	if previous then
		MonsterAI.ChaseEnded:Fire(monster.model) -- đổi người: kết thúc lượt dí cũ trước
	end
	monster.target = p
	monster.chaseGoal = nil
	monster.repathAt = 0
	monster.searchUntil = 0
	monster.quietAfterSearch = false
	monster.noisePos = nil
	monster.chaseStartedAt = os.clock()
	monster.lunging = false
	setState(monster, "Chase")
	monster.model:SetAttribute("ChaseTarget", p.Name)
	refreshChasedBy(p)
	services.FlashlightService.Flick(p) -- đèn pin chập lúc bắt đầu bị dí (GDD 4.11)
	print(`[MonsterAI] {monster.model.Name} dí {p.Name}`)
	MonsterAI.ChaseStarted:Fire(monster.model, p)
end

local function endChase(monster: Monster)
	local target = monster.target
	if target == nil then
		return
	end
	monster.target = nil
	monster.chaseGoal = nil
	--monster.humanoid.WalkSpeed = Config.Monster.PatrolSpeed\
	monster.lunging = false -- tốc độ giảm dần về PatrolSpeed ở stepSpeed
	monster.model:SetAttribute("ChaseTarget", nil)
	refreshChasedBy(target)
	MonsterAI.ChaseEnded:Fire(monster.model)
end

-- Bắt được người này không: không bắt người nằm bò, đã chết hoặc đang miễn nhiễm (GDD 4.8)
local function catchable(p: Player): boolean
	local state = services.PlayerState.Get(p)
	return (state == "Alive" or state == "Hiding") and not scaring[p] and not services.KnockdownService.IsImmune(p)
end

-- Mất dấu: tới chỗ thấy lần cuối nhìn quanh SearchSeconds (vẫn nhìn, vẫn nghe), lục xong mới yên
-- CooldownSeconds rồi về tuyến. Không có chỗ để tới (chỗ cuối nằm trong khu an toàn) thì yên luôn.
local function loseTrack(monster: Monster, reason: string)
	local target = monster.target
	local lastSeenPos = monster.lastSeenPos
	print(`[MonsterAI] {monster.model.Name} mất dấu {if target then target.Name else "?"} ({reason})`)
	endChase(monster)
	if lastSeenPos and not services.WorldService.IsSafe(lastSeenPos) then
		monster.quietAfterSearch = true
		monster.noisePos = lastSeenPos
		investigate(monster)
	else
		monster.quietAfterSearch = false
		monster.quietUntil = os.clock() + Config.Monster.CooldownSeconds
		monster.rejoin = true
		setState(monster, "Patrol")
	end
end

-- Bắt và rời đi

-- Rời chỗ vừa bắt: đi tới điểm tuyến xa nhất, bỏ qua mắt và tai trong CooldownSeconds.
-- Tới nơi trước khi hết giờ thì đi tiếp tuyến (vẫn yên); hết giờ thì về Patrol.
local function startLeave(monster: Monster, catchPos: Vector3)
	monster.quietUntil = os.clock() + Config.Monster.CooldownSeconds
	monster.noisePos = nil
	monster.searchUntil = 0
	monster.quietAfterSearch = false	
	monster.rejoin = false
	setState(monster, "Leave")
	local far = leaveRouteIndex(monster, catchPos)
	if far > 0 then
		monster.routeIndex = far - 1 -- patrol() tăng thêm 1 nên đi tới đúng điểm far
	end
	-- Lùi thẳng ra xa người bị bắt trước: đường Pathfinding tính ngay tại chỗ hay đi tới mép ô lưới
	-- phía người đó rồi mới rẽ, quái ủi vào người. Lùi không được (tường, hố) thì tìm đường luôn.
	local here = monster.root.Position
	local away = Vector3.new(here.X - catchPos.X, 0, here.Z - catchPos.Z)
	if away.Magnitude > 0.01 then
		chaseDirect(monster, here + away.Unit * LEAVE_STEP_AWAY)
	end
	patrol(monster) -- đang lùi thì patrol() không làm gì; lùi xong leave() sẽ gọi lại
end

local function leave(monster: Monster)
	if os.clock() >= monster.quietUntil then
		print(`[MonsterAI] {monster.model.Name} hết thời gian yên`)
		setState(monster, "Patrol")
	end
	patrol(monster) -- đang đi thì patrol() không làm gì
end

-- Bắt được (tạm, chờ animation hù): người chơi đứng im, client quay camera sang quái (Fx "Caught"),
-- quái đứng nhìn. Hết CatchScareSeconds mới phát Caught (tín hiệu chết, KnockdownService xử lý) rồi Leave.
local function catch(monster: Monster, p: Player)
	local root = rootOf(p)
	local catchPos = if root then root.Position else monster.root.Position
	stop(monster)
	setState(monster, "Catch")
	print(`[MonsterAI] {monster.model.Name} bắt được {p.Name}`)
	endChase(monster)
	scaring[p] = true
	if root then
		-- Xóa vận tốc trước khi neo: part neo vẫn giữ vận tốc cũ, Humanoid tưởng còn chạy nên kẹt animation chạy
		root.AssemblyLinearVelocity = Vector3.zero
		root.Anchored = true
		local here = monster.root.Position
		local face = Vector3.new(catchPos.X, here.Y, catchPos.Z)
		if (face - here).Magnitude > 0.1 then
			monster.root.CFrame = CFrame.lookAt(here, face)
		end
	end
	local seconds = Config.Monster.CatchScareSeconds
	Net.FireClient("Fx", p, "Caught", monster.model, seconds)
	task.delay(seconds, function()
		scaring[p] = nil
		if root and root.Parent then
			root.Anchored = false
		end
		if p.Parent == nil then
			return -- người chơi đã thoát
		end
		MonsterAI.Caught:Fire(monster.model, p)
		if monsters[monster.model] and monster.state == "Catch" then
			startLeave(monster, catchPos)
		end
	end)
end

-- Mỗi frame khi đang dí: đủ gần thì bắt ngay, không chờ nhịp think (tránh ủi vào người).
-- Dùng kết quả look() gần nhất (cũ tối đa SenseSeconds): người khuất sau tường thì không bắt.
local function checkCatch(monster: Monster)
	local target = monster.target
	if monster.state ~= "Chase" or target == nil or monster.seen ~= target then
		return
	end
	local targetRoot = rootOf(target)
	if targetRoot and catchable(target)
		and (targetRoot.Position - monster.root.Position).Magnitude <= Config.Monster.CatchRange then
		catch(monster, target)
	end
end

-- Alarm/Siren chỉ làm lộ người đang ở ngoài; người đã khuất trong chỗ trốn thì không
local function alarmReveals(p: Player): boolean
	return (mode == "Alarm" or mode == "Siren")
		and catchable(p)
		and not services.HidingService.IsHidden(p)
end


local function chase(monster: Monster)
	local m = Config.Monster
	local now = os.clock()
	local seen = monster.seen
	if seen and seen ~= monster.target then
		startChase(monster, seen) -- người cũ khuất mà thấy người khác thì đổi sang người đó
	end
	local target = monster.target :: Player
	local targetRoot = rootOf(target)
	if targetRoot and services.WorldService.IsSafe(targetRoot.Position) then
		loseTrack(monster, "vào khu an toàn")
		return
	end
	local visible = seen == target and targetRoot ~= nil
	if targetRoot and alarmReveals(target) then
		visible = true -- Báo động / còi: quái biết chỗ người đang bị dí, trừ khi người đó đã khuất trong chỗ trốn
	end
	if visible then
		monster.lastSeenPos = (targetRoot :: BasePart).Position
		monster.lastSeenAt = now
	end
	if visible and seen == target and catchable(target)
		and ((targetRoot :: BasePart).Position - monster.root.Position).Magnitude <= m.CatchRange then
		catch(monster, target) -- thường checkCatch đã bắt trước ở Heartbeat
		return
	end
	local lastSeenPos = monster.lastSeenPos
	if lastSeenPos == nil or now - monster.lastSeenAt >= m.LoseTrackSeconds then
		loseTrack(monster, `không thấy {m.LoseTrackSeconds} giây`)
		return
	end

	-- Thấy thì nhắm người, khuất thì tới chỗ thấy lần cuối rồi đứng chờ (hết LoseTrackSeconds sẽ đi tìm).
	-- Chỉ tính lại đường khi đã qua ChaseRepathSeconds và đích dịch quá RepathMinMove.
	local goalPos = if visible then (targetRoot :: BasePart).Position else lastSeenPos
	if visible and chaseDirect(monster, goalPos) then
		monster.chaseGoal = goalPos -- đi thẳng được thì cập nhật mỗi nhịp, không cần chờ repath
		return
	end
	local chaseGoal = monster.chaseGoal
	local moved = chaseGoal == nil or (goalPos - chaseGoal).Magnitude >= m.RepathMinMove
	if now >= monster.repathAt and (moved or (visible and monster.goal == nil)) then
		monster.chaseGoal = goalPos
		monster.repathAt = now + m.ChaseRepathSeconds
		MonsterAI.MoveTo(monster.model, goalPos)
	end
end

-- Quyết định trạng thái, chạy mỗi SenseSeconds sau look(). Phần 5 sẽ làm Catch và Leave.
-- Người còn bắt được, ngoài khu an toàn, gần quái nhất (Alarm/Siren)
local function nearestHuntable(monster: Monster): Player?
	local best: Player? = nil
	local bestDistance = math.huge
	for _, p in Players:GetPlayers() do
		local root = rootOf(p)
		if root and alarmReveals(p) and not services.WorldService.IsSafe(root.Position) then
			local distance = (root.Position - monster.root.Position).Magnitude
			if distance < bestDistance then
				best, bestDistance = p, distance
			end
		end
	end
	return best
end


local function think(monster: Monster)
	local state = monster.state
	local quiet = os.clock() < monster.quietUntil
	if monster.seen and (state == "Patrol" or state == "Suspicious") and not quiet then
		startChase(monster, monster.seen)
		state = monster.state
	end
	if (mode == "Alarm" or mode == "Siren") and (state == "Patrol" or state == "Suspicious") and not quiet then
		local prey = nearestHuntable(monster)
		if prey then
			startChase(monster, prey)
			state = monster.state
		end
	end
	if state == "Patrol" then
		if monster.noisePos then
			investigate(monster)
		else
			patrol(monster)
		end
	elseif state == "Suspicious" then
		suspicious(monster)
	elseif state == "Chase" then
		chase(monster)
	elseif state == "Leave" then
		leave(monster)
	end
end

-- Suspicious, đã tới chỗ ồn: quay trái phải quanh hướng ban đầu. Chạy mỗi frame cho mượt,
-- và để look() quét được cả hai bên.
local function stepLookAround(monster: Monster)
	if monster.state ~= "Suspicious" or monster.searchUntil == 0 or monster.goal ~= nil then
		return
	end
	local elapsed = Config.Monster.SearchSeconds - (monster.searchUntil - os.clock())
	local swing = math.rad(LOOK_AROUND_ANGLE) * math.sin(2 * math.pi * elapsed / LOOK_AROUND_PERIOD)
	monster.root.CFrame = CFrame.new(monster.root.Position) * CFrame.Angles(0, monster.searchYaw + swing, 0)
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

-- Dí thẳng: người chơi cùng tầng, giữa hai bên không có tường và sàn liền (không hố, không bậc cao)
-- thì đi thẳng tới, không qua PathfindingService. Navmesh hay trả đường gấp khúc theo mép ô lưới
-- dù đường thẳng trống, quái đi thẳng thêm mấy stud rồi mới rẽ, nhìn như khựng.
chaseDirect = function(monster: Monster, goal: Vector3): boolean
	local floor = groundBelow(monster.root.Position)
	local target = groundBelow(goal)
	if math.abs(target.Y - floor.Y) > DIRECT_MAX_STEP or not clearTo(monster, target) then
		return false
	end
	local flat = Vector3.new(target.X - floor.X, 0, target.Z - floor.Z)
	local steps = math.floor(flat.Magnitude / DIRECT_SAMPLE)
	local lastY = floor.Y
	for i = 1, steps do
		local probe = Vector3.new(floor.X, lastY + DIRECT_MAX_STEP + 1, floor.Z) + flat * (i / (steps + 1))
		local ground = groundBelow(probe)
		if ground == probe or math.abs(ground.Y - lastY) > DIRECT_MAX_STEP then
			return false -- hố, mép tầng hoặc bậc cao: để Pathfinding lo
		end
		lastY = ground.Y
	end
	monster.computing += 1 -- bỏ kết quả computePath còn đang chờ
	monster.goal = target
	monster.waypoints = {
		PathWaypoint.new(floor, Enum.PathWaypointAction.Walk),
		PathWaypoint.new(target, Enum.PathWaypointAction.Walk),
	}
	monster.index = 2
	return true
end

-- Cửa đóng ngay phía trước thì phá (DoorService.Breach chờ BreachSeconds rồi mở), đứng chờ tới khi xong.
-- Cửa khóa: Breach trả false thì bỏ đích (xem LOCKED_DOOR_MEMORY).
local function breachAhead(monster: Monster, direction: Vector3): boolean
	if monster.breaching then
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
	local hit = workspace:Raycast(monster.root.Position, direction * (DOOR_PROBE_DISTANCE + monster.root.Size.Z / 2), params)
	local door = hit and services.DoorService.DoorOf(hit.Instance)
	if door == nil or not services.DoorService.IsClosed(door) then
		return false
	end
	if door == monster.lockedDoor and os.clock() - monster.lockedDoorAt < LOCKED_DOOR_MEMORY then
		stop(monster) -- vẫn là cửa khóa vừa gặp: bỏ đích luôn, không phá lại
		return true
	end
	monster.breaching = true
	local behavior = behaviors[monster.kind]
	local knock = if behavior and behavior.beforeDoor then behavior.beforeDoor(monster.model, door) else 0
	task.spawn(function()
		if knock > 0 then
			monster.model:SetAttribute("Knocking", true)
			print(`[MonsterAI] {monster.model.Name} gõ cửa {door.Name}`)
			task.wait(knock)
			monster.model:SetAttribute("Knocking", nil)
		end
		monster.model:SetAttribute("Breaching", true)
		print(`[MonsterAI] {monster.model.Name} phá cửa {door.Name}`)
		local ok = services.DoorService.Breach(door)
		monster.breaching = false
		monster.model:SetAttribute("Breaching", nil)
		monster.lastProgressPos = monster.root.Position
		monster.stuckTime = 0
		monster.approachTime = 0
		if not ok then
			-- Cửa khóa: tính lại đường thường ra đúng đường cũ (cánh mỏng, Pathfinding không coi là vật cản),
			-- nên bỏ đích này; đang đi tuần thì patrol tự chuyển sang điểm kế.
			monster.lockedDoor = door
			monster.lockedDoorAt = os.clock()
			warn(`[MonsterAI] {monster.model.Name} gặp cửa khóa {door.Name}, bỏ đích {monster.goal}`)
			stop(monster)
		elseif monster.goal then
			-- Cửa vừa bật mở: cánh xoay ra có thể chắn ngay đường cũ. Chờ cánh mở xong và Pathfinding cập nhật
			-- (cánh mở không còn PassThrough) rồi tính lại đường, để quái đi vòng cánh thay vì ủi vào.
			task.wait(BREACH_REPATH_DELAY)
			if monster.goal and monsters[monster.model] then
				computePath(monster)
			end
		end
	end)
	return true
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function stepSpeed(monster: Monster, dt: number)
	local m = Config.Monster
	local velocity = monster.root.AssemblyLinearVelocity
	local actual = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	local speed = math.min(monster.speed, actual + SPEED_SLACK)
	local top = if monster.state == "Chase" then m.ChaseSpeed else m.PatrolSpeed
	if speed < top then
		local accel = if speed < m.PatrolSpeed or monster.lunging
			then m.StartAcceleration
			else (m.ChaseSpeed - m.PatrolSpeed) / m.ChaseRampSeconds
		speed = math.min(speed + accel * dt, top)
	else
		speed = math.max(speed - m.StartAcceleration * dt, top)
	end
	monster.speed = speed
	monster.humanoid.WalkSpeed = speed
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

	-- Bỏ qua các waypoint đã ở trong tầm nhìn trước (cùng tầng).
	-- Đã đứng trên waypoint thì luôn đi tiếp: clearTo chỉ để quyết định có cắt góc sớm hay không,
	-- nếu chờ clearTo ở khúc rẽ sát tường thì quái lắc tới lui quanh waypoint.
	while monster.index < last do
		local waypoint = waypoints[monster.index]
		local distance = flatDistance(waypoint.Position, pos)
		if waypoint.Action == Enum.PathWaypointAction.Jump
			or distance > m.LookAheadDistance
			or math.abs(waypoint.Position.Y - pos.Y) > m.AgentHeight then
			break -- chưa tới gần, khác tầng, hoặc chỗ cần nhảy (xử lý bên dưới)
		end
		if distance > m.ArriveDistance and not clearTo(monster, waypoints[monster.index + 1].Position) then
			break -- chưa tới waypoint, nhắm tắt sang điểm sau sẽ cạ góc tường
		end
		monster.index += 1
	end

	local target = waypoints[monster.index]
	if monster.index == last and flatDistance(target.Position, pos) <= m.ArriveDistance then
		stop(monster) -- tới nơi
		return
	end
		-- Không bước vào khu an toàn. Quái đang đứng sẵn trong đó (spawn nhầm, bị đẩy vào) thì cho đi tiếp để ra.
	if services.WorldService.IsSafe(target.Position) and not services.WorldService.IsSafe(pos) then
		local now = os.clock()
		if now - monster.safeWarnAt >= SAFE_WARN_SECONDS then
			monster.safeWarnAt = now
			warn(`[MonsterAI] {monster.model.Name} dừng ở mép khu an toàn (quái không vào khu an toàn)`)
		end
		stop(monster)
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
		if breachAhead(monster, wanted) then
			monster.humanoid:Move(Vector3.zero)
			return
		end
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
		-- không xóa stuckCount ở đây: computePath đặt approachIndex = 0 sau mỗi lần tính lại,
		-- xóa ở đây thì kẹt bao nhiêu lần cũng không tới bước dịch chuyển
	elseif toTarget < monster.approachBest - PROGRESS_DISTANCE then
		monster.approachBest = toTarget
		monster.approachTime = 0
		monster.stuckCount = 0 -- lại gần được thật thì mới coi là hết kẹt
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
	if services.WorldService.IsSafe(goal) then
		warn(`[MonsterAI] {model.Name} không đi vào khu an toàn`)
		return
	end
	monster.goal = groundBelow(goal)
	monster.stuckCount = 0
	task.spawn(computePath, monster)
end

-- Mắt và tai

-- Người chơi gần nhất mà quái đang thấy, hoặc nil
local function lineOfSight(eye: Vector3, target: Vector3, character: Model, baseExclude: { Instance }): boolean
	local m = Config.Monster
	local exclude = table.clone(baseExclude)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	for _ = 1, SIGHT_MAX_HOPS do
		params.FilterDescendantsInstances = exclude
		local hit = workspace:Raycast(eye, target - eye, params)
		if hit == nil or hit.Instance:IsDescendantOf(character) then
			return true
		end
		local part = hit.Instance
		if part.Transparency < m.SeeThroughTransparency then
			return false -- vật đục chắn mắt (kể cả người chơi khác: người đứng trước thì quái đã thấy họ rồi)
		end
		table.insert(exclude, part)
	end
	return false
end


local function look(monster: Monster): Player?
	local m = Config.Monster
	local eye = monster.root.Position + Vector3.new(0, monster.eyeHeight, 0)
	local forward = monster.root.CFrame.LookVector
	local minDot = math.cos(math.rad(m.SightAngle / 2))

	local exclude: { Instance } = {}
	for model in monsters do
		table.insert(exclude, model)
	end

	local best: Player? = nil
	local bestDistance = math.huge
	for _, p in Players:GetPlayers() do
		local character = p.Character
		local root = rootOf(p)
		local state = services.PlayerState.Get(p)
		local exposed = state == "Alive" or (state == "Hiding" and not services.HidingService.IsHidden(p))
		if character and root and exposed and not services.WorldService.IsSafe(root.Position) then
			local head = character:FindFirstChild("Head")
			local target = if head and head:IsA("BasePart") then head.Position else root.Position
			local toTarget = target - eye
			local distance = toTarget.Magnitude
			local range = m.SightRange * services.Detection.Multiplier(monster.model, p)
			if distance <= range and distance < bestDistance and forward:Dot(toTarget.Unit) >= minDot then
				if lineOfSight(eye, target, character, exclude) then
					best, bestDistance = p, distance
				end
			end
		end
	end

	services.DebugDraw.Cone("vision", eye, forward, m.SightAngle, m.SightRange,
		if best then SEEN_COLOR else VISION_COLOR, m.SenseSeconds + 0.05)
	if best then
		monster.lastSeenPlayer = best
		monster.lastSeenAt = os.clock()
	end
	return best
end

-- Người vừa khuất vào chỗ trốn. Quái thấy họ chui vào: tủ thì mất dấu (tủ an toàn);
-- gầm giường, buồng vệ sinh thì tới lục SearchSeconds rồi bỏ đi (GDD 4.9).
local function onHidden(p: Player, hidden: boolean, spot: Model?)
	if not hidden then
		return
	end
	local now = os.clock()
	for _, monster in monsters do
		local sawEnter = monster.target == p
			or (monster.lastSeenPlayer == p and now - monster.lastSeenAt <= SAW_HIDE_SECONDS)
		if sawEnter and monster.state ~= "Leave" then
			local kind = services.HidingService.SpotKind(p)
			if kind == "Bed" or kind == "Toilet" then
				print(`[MonsterAI] {monster.model.Name} thấy {p.Name} chui vào {kind}, tới lục`)
				local spotPos = if spot then spot:GetPivot().Position else monster.lastSeenPos
				monster.lastSeenPos = spotPos
				loseTrack(monster, `trốn vào {kind}`)
			elseif monster.target == p then
				loseTrack(monster, "trốn vào tủ")
			end
		end
	end
end

-- Tai chỉ ghi chỗ ồn, think() quyết định có đi xem không.
-- Đang dí hoặc đang trong thời gian yên (sau khi bắt) thì bỏ qua.
local function onHeard(pos: Vector3, radius: number, source: string)
	for _, monster in monsters do
		local root = monster.root
		local distance = (pos - root.Position).Magnitude
		if distance > radius or monster.state == "Chase" or os.clock() < monster.quietUntil then
			continue
		end
		monster.noisePos = pos
		services.DebugDraw.Line("hearing", root.Position, pos, HEAR_COLOR, 2)
		if services.DebugDraw.IsOn("hearing") then
			print(`[MonsterAI] {monster.model.Name} nghe "{source}" cách {math.floor(distance)} stud`)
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
		state = "Patrol",
		stateSince = os.clock(),
		route = {},
		routeIndex = 0,
		target = nil,
		lastSeenPos = nil,
		lastSeenAt = 0,
		noisePos = nil,
		quietUntil = 0,
		quietAfterSearch = false,
		safeWarnAt = 0,
		searchUntil = 0,
		searchYaw = 0,
		rejoin = false,
		chaseGoal = nil,
		repathAt = 0,
		chaseStartedAt = 0,
		speed = 0,
		lunging = false,
		lastSeenPlayer = nil,
		stunnedUntil = 0,
		breaching = false,
		held = false,
		lockedDoor = nil,
		lockedDoorAt = 0,
		suppressedAt = nil,
	}
	for _, path in { monster.path, monster.jumpPath } do
		path.Blocked:Connect(function(blockedIndex: number)
			if monster.goal and blockedIndex >= monster.index then
				task.spawn(computePath, monster)
			end
		end)
	end
	--humanoid.WalkSpeed = m.PatrolSpeed
	humanoid.WalkSpeed = 0 -- stepSpeed tăng dần lên PatrolSpeed
	-- Đèn nhẹ đi theo quái (trước mặt và sau lưng, ngoài thân): thấy chi tiết thân quái trong bóng tối
	if m.GlowBrightness > 0 and root:FindFirstChild("MonsterGlow") == nil then
		for _, offset in m.GlowOffsets do
			local attachment = Instance.new("Attachment")
			attachment.Name = "MonsterGlow"
			attachment.Position = offset
			local light = Instance.new("PointLight")
			light.Brightness = m.GlowBrightness
			light.Range = m.GlowRange
			light.Color = m.GlowColor
			light.Shadows = false
			light.Parent = attachment
			attachment.Parent = root
		end
	end
	model:SetAttribute("Kind", kind)
	model:SetAttribute("AIState", "Patrol")
	monsters[model] = monster
	model.Destroying:Connect(function()
		monsters[model] = nil
	end)
	return monster
end

local function spawnAt(kind: string, cframe: CFrame, zone: number?, route: Route?): Model?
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
	local z = zone or zoneNear(monster.root.Position)
	if z then
		assignRoute(monster, z, route)
	end
	if mode == "Suppressed" then
		setSuppressed(monster, true) -- đang điểm danh: cất ngay, hết Suppressed thì quái hiện ra ở chỗ spawn
	end
	return model
end

-- Tạo quái ở điểm đầu của một tuyến chạy đêm nay trong khu `zone`. Khu có nhiều tuyến thì mỗi lần gọi
-- chọn tuyến đang ít quái nhất, nên gọi N lần là N con chia N tuyến (xem MonsterAI.RouteCount).
function MonsterAI.Spawn(kind: string, zone: number): Model?
	local route = pickRoute(zone)
	if route == nil or #route.points == 0 then
		warn(`[MonsterAI] Khu {zone} không có PatrolZone để đặt {kind}`)
		return nil
	end
	return spawnAt(kind, CFrame.new(route.points[1] + Vector3.new(0, SPAWN_LIFT, 0)), zone, route)
end

-- Số tuyến chạy đêm nay trong khu `zone` (NightDirector thả mỗi tuyến một con)
function MonsterAI.RouteCount(zone: number): number
	return #routesOf(zone, currentNight())
end

function MonsterAI.All(): { Model }
	local list = {}
	for model in monsters do
		table.insert(list, model)
	end
	return list
end

-- Suppressed: cất quái vào ServerStorage (không có quái lúc điểm danh); đổi chế độ khác thì đưa lại chỗ cũ
setSuppressed = function(monster: Monster, on: boolean)
	if on and monster.suppressedAt == nil then
		endChase(monster)
		stop(monster)
		-- bỏ dở mọi việc: không còn dí, lục hay đi xem tiếng ồn; AIState không được kẹt ở Chase
		monster.noisePos = nil
		monster.searchUntil = 0
		monster.quietAfterSearch = false
		setState(monster, "Patrol")
		monster.suppressedAt = monster.model:GetPivot()
		local folder = ServerStorage:FindFirstChild(SUPPRESSED_FOLDER)
		if folder == nil then
			folder = Instance.new("Folder")
			folder.Name = SUPPRESSED_FOLDER
			folder.Parent = ServerStorage
		end
		monster.model.Parent = folder
	elseif not on and monster.suppressedAt then
		monster.model.Parent = workspace
		monster.model:PivotTo(monster.suppressedAt :: CFrame)
		monster.suppressedAt = nil
		monster.root:SetNetworkOwner(nil)
		monster.rejoin = true
		monster.quietAfterSearch = false -- bị cất giữa lúc lục: bỏ lượt yên đang chờ
		setState(monster, "Patrol")
	end
end

-- Chỉ NightClock và EventDirector gọi (docs/contracts.md)
function MonsterAI.SetMode(newMode: Types.MonsterMode)
	if mode == newMode then
		return
	end
	print(`[MonsterAI] chế độ {mode} → {newMode}`)
	mode = newMode
	for _, monster in monsters do
		setSuppressed(monster, newMode == "Suppressed")
		if newMode == "Normal" and monster.state == "Chase" and monster.seen ~= monster.target then
			loseTrack(monster, "hết báo động") -- hết Alarm/Siren: không còn biết chỗ người nữa
		end
	end
end

-- Đứng im `sec` giây (pháo chuột), không nhìn, không nghe, không bắt.
-- Ghi attribute Stunned để MonsterAnimation phát Shock.
function MonsterAI.Stun(model: Model, sec: number)
	local monster = monsters[model]
	if monster == nil then
		return
	end
	monster.stunnedUntil = math.max(monster.stunnedUntil, os.clock() + sec)
	stop(monster)
	model:SetAttribute("Stunned", true)
	task.delay(sec, function()
		-- Bị choáng thêm trong lúc chờ thì để lần delay sau tắt; quái đã bị xoá thì thôi
		if monsters[model] == monster and os.clock() >= monster.stunnedUntil - 0.05 then
			model:SetAttribute("Stunned", nil)
		end
	end)
	print(`[MonsterAI] {model.Name} bị choáng {sec} giây`)
end

-- Cho quái dí ngay người này, kể cả đang trong thời gian yên (dùng cho hành vi riêng từng loại, vd Guard
-- nhạy sáng D2.3). lunge = true: chạy ChaseSpeed luôn, không tăng tốc dần. Trả false nếu không dí được
-- (quái đang tắt/choáng/cất, người không bắt được hoặc đang trong khu an toàn).
function MonsterAI.Hunt(model: Model, p: Player, lunge: boolean?): boolean
	local monster = monsters[model]
	local root = rootOf(p)
	if monster == nil or root == nil or not aiEnabled or monster.suppressedAt ~= nil or monster.breaching
		or os.clock() < monster.stunnedUntil or monster.state == "Catch"
		or not catchable(p) or services.WorldService.IsSafe(root.Position) then
		return false
	end
	monster.quietUntil = 0
	startChase(monster, p)
	monster.lastSeenPos = root.Position -- chưa chắc thấy (bị chiếu đèn từ sau lưng): tới chỗ người đó trước
	monster.lastSeenAt = os.clock()
	monster.lunging = lunge == true
	return true
end

-- Lệnh debug

-- Hành vi riêng cho một loại quái (xem type Behavior). Gọi trong Start của service hành vi, vd IntruderAI
function MonsterAI.SetBehavior(kind: string, behavior: Behavior)
	behaviors[kind] = behavior
end

-- Tạo quái ở chỗ bất kỳ (hành vi riêng tự lo đường đi). zone: khu để gán tuyến PatrolZone dự phòng
function MonsterAI.SpawnAt(kind: string, cframe: CFrame, zone: number?): Model?
	return spawnAt(kind, cframe, zone)
end

-- Giữ quái đứng im, tắt mắt và tai, để hành vi riêng tự điều khiển (vd Intruder phá và trèo cửa sổ)
function MonsterAI.SetHeld(model: Model, on: boolean)
	local monster = monsters[model]
	if monster == nil then
		return
	end
	monster.held = on
	if on then
		stop(monster)
		monster.seen = nil
	end
end

local function monsterCommand(p: Player, action: string?, arg: string?)
	local root = rootOf(p)
	if action == "spawn" then
		if root == nil then
			return
		end
		local kind = arg or "Guard"
		local model = spawnAt(kind, root.CFrame * CFrame.new(0, 2, -DEBUG_SPAWN_DISTANCE) * CFrame.Angles(0, math.pi, 0))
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
			monster.rejoin = true -- xong goto thì về điểm tuyến gần nhất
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
	elseif action == "state" then
		local now = os.clock()
		if next(monsters) == nil then
			print("[Debug] Chưa có quái")
		end
		for _, monster in monsters do
			local parts = { `{monster.model.Name}: {monster.state} được {string.format("%.1f", now - monster.stateSince)}s` }
			if monster.target then
				table.insert(parts, `dí {monster.target.Name}`)
			end
			if monster.lastSeenPos then
				table.insert(parts, `thấy lần cuối {string.format("%.1f", now - monster.lastSeenAt)}s trước`)
			end
			if monster.searchUntil > 0 then
				table.insert(parts, `nhìn quanh còn {string.format("%.1f", monster.searchUntil - now)}s`)
			end
			if now < monster.quietUntil then
				table.insert(parts, `yên còn {string.format("%.1f", monster.quietUntil - now)}s`)
			end
			if monster.noisePos then
				table.insert(parts, `ồn chờ xử lý ở {monster.noisePos}`)
			end
			table.insert(parts, `tuyến điểm {monster.routeIndex}/{#monster.route}`)
			table.insert(parts, if monster.goal then `đi tới {monster.goal}` else "đứng yên")
			print(`[Debug]   {table.concat(parts, " · ")}`)
	end
	elseif action == "clear" then
		for model in monsters do
			model:Destroy()
		end
	elseif action == "freeze" then
		local seconds = tonumber(arg) or 5
		for model in monsters do
			MonsterAI.Stun(model, seconds)
		end
		print(`[Debug] Đóng băng mọi quái {seconds} giây`)
	elseif action == "off" or action == "on" then
		aiEnabled = action == "on"
		if not aiEnabled then
			for _, monster in monsters do
				endChase(monster)
				stop(monster)
			end
		end
		print(`[Debug] AI quái: {if aiEnabled then "bật" else "tắt (đứng im)"}`)
	elseif action == "mode" then
		local valid = { Normal = true, Alarm = true, Siren = true, Suppressed = true }
		if arg and valid[arg] then
			MonsterAI.SetMode(arg :: any)
		end
		print(`[Debug] Chế độ quái: {mode} (Normal | Alarm | Siren | Suppressed)`)
	elseif action == "perf" then
		local elapsed = os.clock() - perf.since
		local frames = math.max(perf.frames, 1)
		print(
			`[Debug] MonsterAI {#MonsterAI.All()} quái, {#Players:GetPlayers()} người, {string.format("%.1f", elapsed)} giây: `
				.. `trung bình {string.format("%.3f", perf.frameTime / frames * 1000)} ms/frame, `
				.. `cao nhất {string.format("%.3f", perf.frameMax * 1000)} ms; mắt+quyết định `
				.. `{string.format("%.3f", perf.senseTime / math.max(perf.senseTicks, 1) * 1000)} ms/lần `
				.. `(mỗi {Config.Monster.SenseSeconds} giây)`
		)
	else
		print(`[Debug] {#MonsterAI.All()} quái · chế độ {mode}`)
		for _, monster in monsters do
			print(
				`[Debug]   {monster.model.Name} ({monster.kind}) ở {monster.root.Position} · {monster.state}`
					.. `{if monster.suppressedAt then " (đang cất)" else ""}`
					.. `{if monster.searchUntil > 0 then ` (nhìn quanh còn {math.ceil(monster.searchUntil - os.clock())}s)` else ""}`
					.. `{if monster.target then ` · dí {monster.target.Name}` else ""}`
					.. ` · {if monster.goal then `đang đi, waypoint {monster.index}/{#monster.waypoints}` else "đứng yên"}`
					.. ` · thấy: {if monster.seen then monster.seen.Name else "không"}`
					.. ` · tuyến {monster.model:GetAttribute("Route")} điểm {monster.routeIndex}/{#monster.route}`
			)
		end
	end
end

-- /debug draw route on: tuyến tuần tra (tím), nối điểm cuối về điểm đầu; điểm đang nhắm vẽ to hơn
local function drawRoute(monster: Monster)
	local DebugDraw = services.DebugDraw
	if not DebugDraw.IsOn("route") then
		return
	end
	local route = monster.route
	local seconds = ROUTE_DRAW_SECONDS + 0.05
	for i, point in route do
		DebugDraw.Line("route", point, route[i % #route + 1], ROUTE_COLOR, seconds)
		DebugDraw.Sphere("route", point, if i == monster.routeIndex then 1.2 else 0.6, ROUTE_COLOR, seconds)
	end
end

function MonsterAI.Init(s: { [string]: any })
	services = s
end

function MonsterAI.Start()
	services.NoiseService.Heard:Connect(onHeard)
	services.HidingService.Changed:Connect(onHidden)
	services.DebugService.Register("monster", monsterCommand)

	local senseTimer = 0
	local routeTimer = 0
	RunService.Heartbeat:Connect(function(dt: number)
		senseTimer += dt
		routeTimer += dt
		local started = os.clock()
		local now = started
		local m = Config.Monster
		for _, monster in monsters do
			if monster.suppressedAt then
				continue
			end
			if not aiEnabled or now < monster.stunnedUntil or monster.breaching or monster.held then
				monster.humanoid:Move(Vector3.zero)
				continue
			end
			-- Dí: tăng tốc dần PatrolSpeed → ChaseSpeed trong ChaseRampSeconds (bẻ góc không mất tốc)
			stepSpeed(monster, dt) -- tăng tốc dần đều, bẻ góc không mất tốc
			checkCatch(monster)
			stepMovement(monster, dt)
			stepLookAround(monster)
		end
		if senseTimer >= m.SenseSeconds then
			senseTimer = 0
			local senseStarted = os.clock()
			for _, monster in monsters do
				if monster.suppressedAt or not aiEnabled or now < monster.stunnedUntil or monster.held then
					monster.seen = nil
					continue
				end
				monster.seen = look(monster)
				think(monster)
			end
			perf.senseTicks += 1
			perf.senseTime += os.clock() - senseStarted
		end
		local spent = os.clock() - started
		if now - perf.since >= PERF_WINDOW then
			perf.frames, perf.frameTime, perf.frameMax, perf.senseTicks, perf.senseTime = 0, 0, 0, 0, 0
			perf.since = now
		end
		perf.frames += 1
		perf.frameTime += spent
		perf.frameMax = math.max(perf.frameMax, spent)
		if routeTimer >= ROUTE_DRAW_SECONDS then
			routeTimer = 0
			for _, monster in monsters do
				drawRoute(monster)
			end
		end
	end)
end

return MonsterAI
