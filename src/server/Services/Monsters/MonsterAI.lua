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
--     bị dí. Vừa phát hiện (đang tuần/nghi ngờ) thì sững AlertSeconds: đứng im quay mặt về người đó, không bắt,
--     rồi mới tăng tốc từ 0 (Hunt/lunge, Alarm/Siren, đổi người đang dí thì không sững).
--     Chập đèn pin người bị dí lúc bắt đầu dí; mất dấu sau LoseTrackSeconds.
--   - Yên CooldownSeconds sau mỗi lần bắt hoặc mất dấu: bỏ qua mắt và tai (D1.5).
--   - Chỗ trốn (D1.6): tủ đã đóng thì không thấy; thấy người chui vào gầm giường/buồng vệ sinh thì tới lục
--     SearchSeconds rồi bỏ đi. Chỗ trốn chưa khuất (cửa còn hở) thì thấy như thường.
--   - Cửa (D1.8): gặp cửa đóng trên đường thì DoorService.Breach (BreachSeconds) rồi đi tiếp; cửa khóa thì
--     Pathfinding đi vòng. Không vào khu an toàn (WorldService.IsSafe), người trốn vào đó thì bỏ dí.
--   - Bắt (D1.9): không bắt người nằm bò hoặc đang miễn nhiễm (KnockdownService.IsImmune).
--   - SetMode: Normal; Alarm/Siren = mọi quái biết chỗ người gần nhất (ngoài khu an toàn) và dí luôn;
--     Suppressed = cất quái vào ServerStorage, đổi chế độ khác thì đưa lại chỗ cũ. Stun(monster, sec): đứng im.
--   - Hunt(monster, p, lunge): cho quái dí ngay một người (hành vi riêng của từng loại quái gọi, vd GuardAI).
--   - Chắn đường cho vật mỏng ngoài trời (thân cây, cột đèn, cột loa…): Pathfinding không thấy part mỏng dưới
--     khoảng 3 stud nên vạch đường sát rồi quái kẹt. Lúc chạy, mỗi vật nhỏ ngoài trời (cột đèn, biển báo, ghế
--     đá, thân cây…) có thêm một khối vô hình phủ hộp bao, nới 1 stud mỗi bên (Workspace/MonsterPathBlockers, nhóm va chạm MonsterPathBlocker không va với ai, CanQuery = false):
--     chỉ Pathfinding né, người chơi, quái và tia nhìn đi xuyên như không có.
-- Lệnh debug: /debug monster spawn [kind] | goto [tên người chơi] | noise [bán kính] | stop | list | state | clear
--             | freeze [giây] | off | on | mode <Normal|Alarm|Siren|Suppressed> | perf
-- Vẽ debug: /debug draw path on (đường đi), /debug draw vision on (nón nhìn: xanh = chưa thấy, đỏ = thấy),
--           /debug draw hearing on (tiếng ồn quái nghe được)
--           /debug draw hear on (vòng nghe 360°: hồng người chạy, cam đi bộ, vàng đi chậm; vòng chạm đỏ)
local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local PhysicsService = game:GetService("PhysicsService")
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
local HEAR_SLOW_COLOR = Color3.fromRGB(255, 230, 80)
local HEAR_RUN_COLOR = Color3.fromRGB(255, 90, 170)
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
local TWIN_DOOR_RANGE = 8 -- stud: cửa 2 cánh tách 2 Model cùng tên cùng cha, cách nhau trong bấy nhiêu thì phá cả hai
local DEBUG_SPAWN_DISTANCE = 25 -- /debug monster spawn: đặt quái trước mặt người gõ bấy nhiêu stud
local SUPPRESSED_FOLDER = "MonstersSuppressed" -- ServerStorage: chỗ cất quái lúc Suppressed
local PERF_WINDOW = 5 -- giây: /debug monster perf tính trung bình trong khoảng này
local SIGHT_MAX_HOPS = 8 -- số vật nhìn xuyên tối đa trên một tia
local SAFE_WARN_SECONDS = 5 -- in cảnh báo "mép khu an toàn" tối đa mỗi bấy nhiêu giây cho mỗi quái
local SAFE_EDGE_MARGIN = 3 -- (Thành 15/12) đích trong khu an toàn: dời ra ngoài mép gần nhất bấy nhiêu stud
local REJOIN_MOVE = 4 -- stud: ngoài lúc dí, nhích khỏi chỗ cũ bấy nhiêu mới tính là đi được (RejoinStuckSeconds)
local REJOIN_RETRY = 3 -- giây: dịch chuyển về tuyến mà chưa có điểm khuất mắt người chơi thì thử lại sau bấy nhiêu
local STARE_SPOT_REACH = 2 -- stud: tới gần stareSpot bấy nhiêu (ngang) là đứng lại nhìn
local CHASE_PROGRESS_MOVE = 5 -- stud: lúc dí, nhích khỏi chỗ cũ bấy nhiêu là còn tiến triển (ChaseStuckGiveUp)
local CHASE_PROGRESS_CLOSER = 2 -- stud: hoặc lại gần người bị dí thêm bấy nhiêu
local OUTDOOR_PROBE = 60 -- stud: dò mái phía trên người chơi để biết đang ở ngoài trời
local STUCK_HOP_STEP = 0.5 -- stud: dò chỗ dịch chuyển khi kẹt mỗi bấy nhiêu stud dọc đường
local STUCK_HOP_MIN = 1 -- stud: dịch chuyển ít nhất bấy nhiêu (tránh đặt lại đúng chỗ kẹt)
local STUCK_HOP_PROBE_UP = 1.5 -- stud: dò sàn chỗ dịch chuyển từ cao hơn điểm đường bấy nhiêu
local STUCK_HOP_PROBE_DOWN = 3 -- stud: và thấp hơn điểm đường tối đa bấy nhiêu (xa hơn là lơ lửng, không đặt)
local SPEED_SLACK = 2 -- stud/giây: tốc độ đặt cho quái không vượt tốc độ thật quá bấy nhiêu (dừng, kẹt thì tăng tốc lại từ đầu)
local BLOCKER_GROUP = "MonsterPathBlocker"
local BLOCKER_FOLDER = "MonsterPathBlockers"
local BLOCKER_SIZE = 4 -- stud: khối chắn tối thiểu bấy nhiêu mỗi chiều ngang (Pathfinding thấy được)
-- Vật "nhỏ" ngoài trời cần chắn: chiều ngang hẹp dưới THIN_MAX, dài dưới SMALL_MAX_LENGTH, diện tích dưới
-- SMALL_MAX_AREA (cột đèn có tay đèn, biển báo, ghế đá, thân cây, cột loa…)
local THIN_MAX = 6
local SMALL_MAX_LENGTH = 10
local SMALL_MAX_AREA = 30
local THIN_MIN_HEIGHT = 2 -- stud: thấp hơn bấy nhiêu thì bỏ qua (quái bước qua)
local THIN_MAX_BOTTOM = 14 -- stud (độ cao Y): đáy cao hơn bấy nhiêu là đồ trên lầu, mái… bỏ qua
local BUILDING_MARGIN = 3 -- stud: vật trong hộp tòa (nới bấy nhiêu) là đồ trong nhà, khung cửa: không chắn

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
	noiseSource: string?, -- nguồn của noisePos: "task", "run", "door", "footsteps", "lost", "other", "debug"
	lureBox: { cf: CFrame, size: Vector3 }?, -- StayOutdoors: tòa có tiếng ồn gần nhất (chống dụ, LureEnterCount)
	lureAt: number,
	lureCount: number, -- số lần liền nghe ồn trong cùng tòa đó, mỗi lần cách nhau không quá LureWindowSeconds
	lureIgnoreUntil: number, -- bị dụ: bỏ qua tiếng ồn của lureBox tới mốc này
	quietUntil: number, -- trước mốc này quái bỏ qua mắt và tai
	avoidPlayer: Player?, -- người vừa bị quái này bắt: tuần tra tránh chỗ đó (CatchAwayRange)
	avoidPos: Vector3?,
	avoidUntil: number, -- hết tránh lúc này; người đó còn nằm bò thì vẫn tránh
	quietAfterSearch: boolean, -- mất dấu: lục (nhìn quanh) xong mới bắt đầu yên CooldownSeconds
	searchUntil: number, -- Suspicious: os.clock() lúc hết nhìn quanh; 0 = chưa bắt đầu nhìn quanh
	searchYaw: number, -- hướng (radian quanh trục đứng) lúc bắt đầu nhìn quanh
	rejoin: boolean, -- lần Patrol tới đi về điểm tuyến gần nhất thay vì điểm kế
	chaseGoal: Vector3?, -- Chase: chỗ đã gửi MoveTo lần gần nhất
	repathAt: number, -- Chase: trước mốc này không tính lại đường
	chaseStartedAt: number, -- os.clock() lúc bắt đầu dí, để tăng tốc dần
	speed: number, -- WalkSpeed đang đặt, tăng dần đều (stepSpeed)
	lunging: boolean, -- Hunt lunge: tăng tốc theo StartAcceleration thẳng tới ChaseSpeed
	alertUntil: number, -- Chase: vừa phát hiện, đứng im tới mốc này rồi mới đuổi (AlertSeconds); 0 = không sững
	lastSeenPlayer: Player?, -- người thấy gần nhất (kể cả khi không dí)
	stunnedUntil: number, -- Stun: trước mốc này đứng im
	breaching: boolean, -- đang phá cửa (DoorService.Breach đang chờ)
	held: boolean,
	lockedDoor: Instance?, -- cửa khóa vừa gặp (phá không được); nhớ LOCKED_DOOR_MEMORY giây để không phá lại
	lockedDoorAt: number,
	suppressedAt: CFrame?, -- Suppressed: chỗ đứng lúc bị cất
	safeWarnAt: number, -- os.clock() lần cuối in cảnh báo "mép khu an toàn" (tránh in mỗi frame)
	sightTime: { [Player]: number }, -- giây đã thấy liên tục từng người (loại quái có NoticeSeconds, GDD v1.0 5.1)
	spotted: Player?, -- người đã bị phát hiện ở lần nhìn gần nhất (đủ thời gian nhìn hoặc ở quá gần)
	safeWaitUntil: number, -- Chase: người chạy vào khu an toàn thì đứng ngoài tới mốc này rồi bỏ đi; 0 = không chờ
	stareUntil: number, -- Patrol: đang đứng nhìn người trong khu an toàn tới mốc này; 0 = không
	stareTarget: Player?,
	stareCooldownUntil: number, -- trước mốc này không đứng nhìn khu an toàn nữa
	patrolPath: Path, -- đi tuần: bán kính lớn hơn (PatrolAgentRadius) để không cọ tường, kẹt góc
	routeDwell: { number }, -- giây đứng nhìn ở từng điểm tuyến (thuộc tính Dung), 0 = không dừng
	routeDir: number, -- 1 hoặc -1: chiều đi tuyến (tới cuối tuyến có thể đảo chiều, ReverseChance)
	dwellUntil: number, -- đang đứng nhìn ở điểm tuyến tới mốc này
	pauseUntil: number, -- (17/12) dí quá ChaseMaxSeconds: đứng yên tới mốc này rồi về tuyến
	relentless: boolean, -- (17/12) chạy về nhà an toàn: dí không ngừng (SetRelentless), hết lượt dí thì tắt
	dwellIndex: number, -- điểm tuyến đã đứng nhìn gần nhất (không đứng lại 2 lần liền)
	slot: string?, -- chỗ của Guard (G1, G2, G3); mỗi chỗ có tối đa 3 tuyến theo kịch bản (Variant)
	variant: string?, -- kịch bản tuyến đang đi: DauDem, GiuaDem, MatDien
	touchTime: { [Player]: number }, -- giây người chơi ở liên tục trong vòng chạm (TouchRadius)
	giveUpUntil: { [Player]: number }, -- kẹt lúc dí quá ChaseStuckGiveUp: quái này bỏ qua người đó tới mốc này
	chaseAnchor: Vector3, -- Chase: chỗ đứng lúc còn tiến triển gần nhất
	chaseBest: number, -- Chase: khoảng cách tới người bị dí lúc tiến triển gần nhất
	chaseProgressAt: number, -- Chase: os.clock() lần tiến triển gần nhất
	pathFails: number, -- ngoài lúc dí: số lần liền không tìm được đường
	moveAnchor: Vector3, -- ngoài lúc dí: chỗ đứng lúc nhích được REJOIN_MOVE stud gần nhất
	moveStuckTime: number, -- ngoài lúc dí: giây có đường mà không nhích khỏi moveAnchor
	rejoinTryAt: number, -- dịch chuyển về tuyến: trước mốc này không thử lại
}

local services: { [string]: any } = {}
local monsters: { [Model]: Monster } = {}
export type Behavior = {
	roam: ((Model) -> Vector3?)?,
	beforeDoor: ((Model, Instance) -> number)?,
	-- Được dí người này không (vd Intruder không dí ra ngoài tòa quá ChaseLeash stud). Bỏ qua khi Alarm/Siren.
	mayChase: ((Model, Player) -> boolean)?,
	onCatch: ((Model, Player, Vector3) -> ())?, -- vừa bắt được người (vd Intruder đổi tòa)
	rejoinPoints: ((Model) -> { Vector3 }?)?, -- điểm tuyến đang đi, để dịch chuyển về khi kẹt (mặc định monster.route)
	-- mayChase = false mà có hàm này: thay vì mất dấu, tới chỗ nó trả về (vd mép vùng sáng) đứng nhìn người đó
	-- BlockedStareSeconds giây; người ra khỏi vùng cấm thì dí tiếp, hết giờ thì về tuyến. nil = mất dấu như cũ
	stareSpot: ((Model, Player) -> Vector3?)?,
}
local behaviors: { [string]: Behavior } = {}
local mode: Types.MonsterMode = "Normal"
local scaring: { [Player]: boolean } = {} -- đang trong cảnh bị bắt (CatchScareSeconds): quái khác không bắt lại
local catchLog: { [Player]: { number } } = {} -- os.clock() các lần bị bắt gần đây (giới hạn CatchLimit mỗi CatchWindowSeconds)
local owedIgnore: { [Player]: boolean } = {} -- vừa đủ CatchLimit lần: đứng dậy mới bắt đầu tính CatchIgnoreSeconds
local ignoredUntil: { [Player]: number } = {} -- bị bắt quá giới hạn: mọi quái bỏ qua người này tới mốc này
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

-- Thông số theo loại quái: Config.<Kind>.<key> (vd Config.Guard.PatrolSpeed) đè lên Config.Monster.<key>.
-- Giá trị là bảng theo đêm ({ [1] = 8, [2] = 10 }) thì lấy theo đêm hiện tại.
-- Tiến độ task của đêm 0–1 (TasksDone / TasksTotal); chưa có task thì 0
local function taskProgress(): number
	local taskService = services.TaskService
	if taskService == nil or taskService.Progress == nil then
		return 0
	end
	local done, _, total = taskService.Progress()
	if type(done) ~= "number" or type(total) ~= "number" or total <= 0 then
		return 0
	end
	return math.clamp(done / total, 0, 1)
end

-- Nội suy Min → Max theo tiến độ task (Config.Monster.TaskScaling, ChaseMaxSeconds)
local function byTasks(range: { Min: number, Max: number }): number
	return range.Min + (range.Max - range.Min) * taskProgress()
end

local SCALED: { [string]: number } = {} -- khoá → 1 (nhân) hoặc -1 (chia) theo Config.Monster.TaskScaling
for _, key in Config.Monster.TaskScaling.Keys do
	SCALED[key] = 1
end
for _, key in Config.Monster.TaskScaling.InverseKeys do
	SCALED[key] = -1
end

local function tuning(monster: Monster, key: string): any
	local own = (Config :: any)[monster.kind]
	local value = if type(own) == "table" and own[key] ~= nil then own[key] else (Config.Monster :: any)[key]
	if type(value) == "table" and value[1] ~= nil and type(value[1]) == "number" and #value <= 3 then
		value = value[currentNight()] or value[1]
	end
	local scale = SCALED[key]
	if scale and type(value) == "number" then
		local scaling = Config.Monster.TaskScaling :: any
		local minByKey = scaling.MinByKey or {}
		local maxByKey = scaling.MaxByKey or {}
		local factor = byTasks({ Min = minByKey[key] or scaling.Min, Max = maxByKey[key] or scaling.Max })
		return if scale > 0 then value * factor else value / factor
	end
	return value
end

-- Bán kính nghe theo cách người chơi đang đi (MoveMode): chạy HearRadiusRun, đi chậm HearRadiusSlow, còn lại
-- (đi bộ) HearRadius. Loại quái thiếu khóa chạy / chậm thì dùng HearRadius. nil = loại quái không nghe 360°
-- Người chạy êm (chỉ số RunNoise của nhân vật, RoleService) thì vòng nghe lúc chạy nhỏ lại
local function hearRadiusFor(monster: Monster, moveMode: any, p: Player): number?
	local walk = tuning(monster, "HearRadius")
	if walk == nil then
		return nil
	end
	if moveMode == "Run" then
		return (tuning(monster, "HearRadiusRun") or walk) * services.RoleService.Stat(p, "RunNoise")
	elseif moveMode == "Slow" then
		return tuning(monster, "HearRadiusSlow") or walk
	end
	return walk
end

-- Người ở `offset` (vị trí người - vị trí quái) có lọt vòng nghe bán kính ngang `radius` không. Vòng nghe là
-- elip dẹt: ngang `radius`, đứng Config.Monster.HearHeight (đè theo loại quái), để không nghe xuyên tầng
local function inHearRange(monster: Monster, offset: Vector3, radius: number): boolean
	local height = tuning(monster, "HearHeight") or radius
	local h = (offset.X * offset.X + offset.Z * offset.Z) / (radius * radius)
	local v = (offset.Y * offset.Y) / (height * height)
	return h + v <= 1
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

-- Một tuyến: các điểm theo Order. Slot (G1, G2, G3) là "chỗ" của một Guard; mỗi chỗ có thể có nhiều tuyến
-- theo kịch bản (Variant: DauDem, GiuaDem, MatDien), mỗi lúc Guard chỉ đi một tuyến (GDD v1.0 mục 6.2).
-- Điểm không có Slot thì tuyến đó là một chỗ riêng (cách cũ: mỗi tuyến một con).
type Route = { name: string, points: { Vector3 }, dwell: { number }, slot: string, variant: string? }

local VARIANT_ORDER = { "DauDem", "GiuaDem", "MatDien" }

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
		local positions, dwell = {}, {}
		for _, point in points do
			table.insert(positions, point.Position)
			local dung = point:GetAttribute("Dung")
			table.insert(dwell, if typeof(dung) == "number" then dung else 0)
		end
		local slot = points[1]:GetAttribute("Slot")
		local variant = points[1]:GetAttribute("Variant")
		table.insert(list, {
			name = name,
			points = positions,
			dwell = dwell,
			slot = if typeof(slot) == "string" and slot ~= "" then slot else name,
			variant = if typeof(variant) == "string" and variant ~= "" then variant else nil,
		})
	end
	table.sort(list, function(a, b)
		return a.name < b.name
	end)
	return list
end

-- Các chỗ (Slot) của khu trong đêm, sắp theo tên
local function slotsOf(zone: number): { string }
	local seen, list = {}, {}
	for _, route in routesOf(zone, currentNight()) do
		if not seen[route.slot] then
			seen[route.slot] = true
			table.insert(list, route.slot)
		end
	end
	table.sort(list)
	return list
end

-- Kịch bản tuyến đang hợp: đang cúp điện (NightState.MatDien) thì MatDien, còn lại DauDem.
-- (Đổi sang GiuaDem theo task đang mở: chưa làm, GDD cho cắt trước tiên nếu trễ.)
local function wantedVariant(): string
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	if nightState and nightState:GetAttribute("MatDien") == true then
		return "MatDien"
	end
	return "DauDem"
end

-- Tuyến của chỗ `slot` theo kịch bản `variant`; không có kịch bản đó thì lấy kịch bản đầu tiên có
local function routeOfSlot(zone: number, slot: string, variant: string?): Route?
	local bySlot: { [string]: Route } = {}
	local any: Route? = nil
	for _, route in routesOf(zone, currentNight()) do
		if route.slot == slot then
			bySlot[route.variant or ""] = route
			any = any or route
		end
	end
	if variant and bySlot[variant] then
		return bySlot[variant]
	end
	for _, name in VARIANT_ORDER do
		if bySlot[name] then
			return bySlot[name]
		end
	end
	return any
end

-- Số quái đang giữ chỗ `slot`
-- Số quái cùng loại `kind` đang giữ chỗ `slot` (Intruder cũng có tuyến nhưng không tính chỗ của Guard)
local function slotUsers(slot: string, kind: string?): number
	local count = 0
	for _, monster in monsters do
		if monster.slot == slot and (kind == nil or monster.kind == kind) then
			count += 1
		end
	end
	return count
end

-- Chọn tuyến cho một con quái mới trong khu: chỗ (Slot) ít quái nhất (khu có 2 chỗ thì 2 con chia nhau);
-- hòa thì lấy chỗ có điểm gần `near` nhất, không có `near` thì theo tên. Tuyến theo kịch bản đang hợp.
local function pickRoute(zone: number, near: Vector3?, kind: string?): Route?
	local best: Route? = nil
	local bestUsers, bestDistance = math.huge, math.huge
	for _, slot in slotsOf(zone) do
		local route = routeOfSlot(zone, slot, wantedVariant())
		if route then
			local users = slotUsers(slot, kind)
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
	end
	return best
end

-- Khu của điểm tuần tra gần nhất (dùng khi spawn bằng lệnh debug, không biết khu). Chỉ xét điểm trong Workspace
-- (bản sao lưu trong ServerStorage còn tag thì bỏ) và ưu tiên điểm chạy đêm nay, để quái có tuyến mà đi
-- (trước đây lấy nhầm điểm sao lưu của khu 1 nên quái debug cạnh nhà 41 Đêm 2 không có tuyến, đứng yên).
local function zoneNear(pos: Vector3): number?
	local night = currentNight()
	local best: number? = nil
	local bestDistance = math.huge
	local fallback: number? = nil
	local fallbackDistance = math.huge
	for _, point in services.WorldService.Tagged(PATROL_TAG) do
		local zone = point:GetAttribute("Zone")
		if point:IsA("BasePart") and typeof(zone) == "number" and point:IsDescendantOf(workspace) then
			local distance = (point.Position - pos).Magnitude
			if runsOnNight(point, night) then
				if distance < bestDistance then
					best, bestDistance = zone, distance
				end
			elseif distance < fallbackDistance then
				fallback, fallbackDistance = zone, distance
			end
		end
	end
	return best or fallback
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
	local picked = chosen or pickRoute(zone, monster.root.Position, monster.kind)
	local route = if picked then picked.points else {}
	local name = if picked then picked.name else nil
	monster.route = route
	monster.routeDwell = if picked then picked.dwell else {}
	monster.slot = if picked then picked.slot else nil
	monster.variant = if picked then picked.variant else nil
	monster.routeDir = 1
	monster.dwellIndex = 0
	monster.model:SetAttribute("Zone", zone)
	monster.model:SetAttribute("Slot", monster.slot)
	monster.model:SetAttribute("Variant", monster.variant)
	-- routeIndex là điểm vừa tới; đặt ngay trước điểm gần nhất để bước Patrol đầu tiên đi tới điểm đó
	monster.routeIndex = math.max(nearestRouteIndex(monster) - 1, 0)
	monster.model:SetAttribute("Route", name)
	print(`[MonsterAI] {monster.model.Name} tuần tra tuyến {name or "(không có)"} · {#route} điểm`)
end


-- Điểm tuyến kế theo routeDir, quay vòng ở hai đầu
local function wrapIndex(monster: Monster, index: number): number
	local count = #monster.route
	return if index > count then 1 elseif index < 1 then count else index
end

-- Điểm này có nằm trong vùng quái đang tránh sau khi bắt người không (CatchAwayRange; loại quái không ghi thì không tránh)
local function avoids(monster: Monster, point: Vector3): boolean
	local p, center = monster.avoidPlayer, monster.avoidPos
	if p == nil or center == nil then
		return false
	end
	if os.clock() >= monster.avoidUntil and services.PlayerState.Get(p) ~= "Downed" then
		monster.avoidPlayer = nil
		monster.avoidPos = nil
		return false
	end
	return (point - center).Magnitude < (tuning(monster, "CatchAwayRange") or 0)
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
	local now = os.clock()
	if now < monster.dwellUntil then
		return -- đang đứng nhìn ở điểm có Dung
	end
	-- Vừa tới điểm có Dung: đứng nhìn quanh bấy nhiêu giây (GDD v1.0 6.2)
	local at = monster.routeIndex
	local dwell = monster.routeDwell[at] or 0
	if at > 0 and dwell > 0 and monster.dwellIndex ~= at and not monster.rejoin then
		monster.dwellIndex = at
		monster.dwellUntil = now + dwell
		local look = monster.root.CFrame.LookVector
		monster.searchYaw = math.atan2(-look.X, -look.Z)
		return
	end
	if monster.rejoin then
		-- vừa rời tuyến (đi xem tiếng ồn, lệnh goto): về điểm gần nhất, không quay lại điểm kế cũ
		monster.rejoin = false
		monster.routeIndex = math.max(nearestRouteIndex(monster) - monster.routeDir, 0)
	end
	local nextIndex = monster.routeIndex + monster.routeDir
	if nextIndex > #route or nextIndex < 1 then
		-- Hết một vòng: kịch bản đổi (vd vừa cúp điện) thì sang tuyến mới, đi tới điểm gần nhất của nó
		local zone = monster.model:GetAttribute("Zone")
		if monster.slot and typeof(zone) == "number" then
			local wanted = routeOfSlot(zone, monster.slot, wantedVariant())
			if wanted and wanted.name ~= monster.model:GetAttribute("Route") then
				assignRoute(monster, zone, wanted)
				monster.rejoin = true
				patrol(monster)
				return
			end
		end
		-- Tới cuối tuyến: ReverseChance đảo chiều, còn lại quay vòng
		if math.random() < (tuning(monster, "ReverseChance") or 0) then
			monster.routeDir = -monster.routeDir
			nextIndex = monster.routeIndex + monster.routeDir
		end
		if nextIndex > #route then
			nextIndex = 1
		elseif nextIndex < 1 then
			nextIndex = #route
		end
	end
	-- Vừa bắt người: không đi vào lại chỗ đó. Điểm kế nằm trong vùng tránh thì quay đầu, cả hai phía đều vướng thì đứng chờ
	local current = route[monster.routeIndex]
	if current and avoids(monster, route[nextIndex]) and not avoids(monster, current) then
		monster.routeDir = -monster.routeDir
		nextIndex = wrapIndex(monster, monster.routeIndex + monster.routeDir)
		if avoids(monster, route[nextIndex]) then
			return
		end
	end
	monster.routeIndex = nextIndex
	MonsterAI.MoveTo(monster.model, route[monster.routeIndex])
end

-- Hộp các tòa (tag Building: Part, hoặc Model lấy hộp bao), nạp lần đầu khi cần
local buildingBoxes: { { cf: CFrame, size: Vector3 } }? = nil
local function boxesOfBuildings(): { { cf: CFrame, size: Vector3 } }
	if buildingBoxes == nil then
		local list = {}
		for _, inst in CollectionService:GetTagged("Building") do
			if inst:IsA("BasePart") then
				table.insert(list, { cf = inst.CFrame, size = inst.Size })
			elseif inst:IsA("Model") then
				local cf, size = inst:GetBoundingBox()
				table.insert(list, { cf = cf, size = size })
			end
		end
		buildingBoxes = list
	end
	return buildingBoxes :: { { cf: CFrame, size: Vector3 } }
end

-- Hộp tòa chứa pos (nil = ngoài trời)
local function buildingBoxAt(pos: Vector3): { cf: CFrame, size: Vector3 }?
	for _, box in boxesOfBuildings() do
		local p = box.cf:PointToObjectSpace(pos)
		local half = box.size / 2
		if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then
			return box
		end
	end
	return nil
end

-- pos ở trong tòa thì trả về chỗ ngoài trời sát bức tường gần pos nhất (ra ngoài OUTDOOR_STEP stud), cao
-- ngang `y` (chân quái đang đứng, MoveTo tự tìm sàn bên dưới). pos ngoài trời thì nil.
-- Thử 4 mặt tòa từ gần tới xa, lấy mặt đầu tiên mà chỗ đó ngoài trời thật: không nằm trong tòa nào và không có
-- mái phía trên (Thành 02/12: mặt nam hội trường 12 rơi vào khu sân khấu nối dài, đường tới đó xuyên qua hội
-- trường). Không mặt nào đạt thì lấy mặt gần nhất như trước.
local OUTDOOR_STEP = 4
local ROOF_PROBE = 60 -- stud: dò mái phía trên chỗ ngoài trời
local function underRoof(pos: Vector3): boolean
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
	params.RespectCanCollide = true
	return workspace:Raycast(pos + Vector3.new(0, 3, 0), Vector3.new(0, ROOF_PROBE, 0), params) ~= nil
end

local function outsideOf(pos: Vector3, y: number): Vector3?
	local box = buildingBoxAt(pos)
	if box == nil then
		return nil
	end
	local p = box.cf:PointToObjectSpace(pos)
	local half = box.size / 2
	local faces = {
		{ gap = half.X - p.X, out = Vector3.new(half.X + OUTDOOR_STEP, p.Y, p.Z) },
		{ gap = half.X + p.X, out = Vector3.new(-half.X - OUTDOOR_STEP, p.Y, p.Z) },
		{ gap = half.Z - p.Z, out = Vector3.new(p.X, p.Y, half.Z + OUTDOOR_STEP) },
		{ gap = half.Z + p.Z, out = Vector3.new(p.X, p.Y, -half.Z - OUTDOOR_STEP) },
	}
	table.sort(faces, function(a, b)
		return a.gap < b.gap
	end)
	for _, face in faces do
		local world = box.cf:PointToWorldSpace(face.out)
		local spot = Vector3.new(world.X, y, world.Z)
		if buildingBoxAt(spot) == nil and not underRoof(spot) then
			return spot
		end
	end
	local world = box.cf:PointToWorldSpace(faces[1].out)
	return Vector3.new(world.X, y, world.Z)
end

-- Nghe ồn: tới chỗ ồn. Đang tới hoặc đang nhìn quanh mà có tiếng mới thì đổi đích.
-- Loại quái có StayOutdoors (Guard): chỉ vào nhà khi đang dí; chỗ ồn trong tòa thì chỉ nghi ngờ: tới chỗ ngoài
-- trời sát tường gần chỗ ồn nhất, đứng nhìn quanh rồi về tuyến (mất dấu trong tòa cũng vậy: GDD v1.0 5.4).
--   IndoorChance (theo đêm, Tiến 30/12): phần số lần đó Guard vào tận chỗ ồn trong tòa, lục rồi mới về tuyến.
--   Chống dụ (Thành 02/12): người chơi đứng trong nhà chạy / gây ồn liên tục để Guard ra sát tường, quay về, lại
--   bị gọi ra, câu giờ cho người khác. Nghe ồn trong CÙNG một tòa lần thứ LureIgnoreCount, mỗi lần cách nhau không
--   quá LureWindowSeconds, thì bỏ qua tiếng ồn của tòa đó LureIgnoreSeconds giây (còn ồn thì gia hạn), cứ đi tuần
--   tiếp. Tiếng ồn của task và chỗ mất dấu không tính (làm task bình thường vẫn bị nghi ngờ từ ngoài).
-- Loại quái có StayIndoors (Intruder): đang ở trong tòa mà chỗ ồn ở ngoài tòa đó thì chỉ nghi ngờ: đứng tại chỗ
-- quay về phía tiếng ồn, nhìn quanh rồi đi tiếp, không ra ngoài.
local function investigate(monster: Monster)
	local noise = monster.noisePos :: Vector3
	local source = monster.noiseSource
	monster.noisePos = nil
	monster.noiseSource = nil
	monster.searchUntil = 0
	if tuning(monster, "StayOutdoors") == true then
		local box = buildingBoxAt(noise)
		if box and source ~= "task" and source ~= "lost" then
			local now = os.clock()
			local ignoreFor = tuning(monster, "LureIgnoreSeconds") or 0
			if monster.lureBox == box and now < monster.lureIgnoreUntil then
				monster.lureIgnoreUntil = now + ignoreFor -- còn dụ thì còn bỏ qua
				return -- giữ nguyên việc đang làm (đi tuần / nhìn quanh)
			end
			if monster.lureBox == box and now - monster.lureAt <= (tuning(monster, "LureWindowSeconds") or 0) then
				monster.lureCount += 1
			else
				monster.lureCount = 1
			end
			monster.lureBox = box
			monster.lureAt = now
			if monster.lureCount >= (tuning(monster, "LureIgnoreCount") or math.huge) then
				monster.lureCount = 0
				monster.lureIgnoreUntil = now + ignoreFor
				print(`[MonsterAI] {monster.model.Name} bị dụ: bỏ qua tiếng ồn trong tòa này {ignoreFor} giây`)
				return
			end
		end
		local goIn = math.random() < (tuning(monster, "IndoorChance") or 0)
		local outside = if goIn then nil else outsideOf(noise, monster.root.Position.Y)
		if outside then
			noise = outside
		end
	elseif tuning(monster, "StayIndoors") == true then
		local here = buildingBoxAt(monster.root.Position)
		if here and buildingBoxAt(noise) ~= here then
			local pos = monster.root.Position
			local face = Vector3.new(noise.X, pos.Y, noise.Z)
			if (face - pos).Magnitude > 0.5 then
				monster.root.CFrame = CFrame.lookAt(pos, face)
			end
			setState(monster, "Suspicious")
			stop(monster) -- đứng yên: suspicious() thấy không có đích thì bắt đầu nhìn quanh
			return
		end
	end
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
		monster.searchUntil = os.clock() + tuning(monster, "SearchSeconds")
	elseif os.clock() >= monster.searchUntil then
		monster.searchUntil = 0
		if monster.quietAfterSearch then
			-- lục xong chỗ mất dấu: giờ mới yên, để quái không quay lại dí ngay người vừa thoát
			monster.quietAfterSearch = false
			monster.quietUntil = os.clock() + (tuning(monster, "LoseQuietSeconds") or tuning(monster, "CooldownSeconds"))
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

-- alert: số giây sững trước khi đuổi (chỉ tryChase truyền, lúc vừa phát hiện); nil = đuổi luôn
local function startChase(monster: Monster, p: Player, alert: number?)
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
	monster.alertUntil = if alert then os.clock() + alert else 0
	-- Ghi trước AIState để client (Audio) thấy AlertUntil ngay khi vào Chase: âm đuổi chờ hết sững mới phát
	monster.model:SetAttribute("AlertUntil", if alert then workspace:GetServerTimeNow() + alert else nil)
	monster.safeWaitUntil = 0
	monster.chaseAnchor = monster.root.Position
	monster.chaseBest = math.huge
	monster.chaseProgressAt = os.clock()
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
	monster.relentless = false
	monster.chaseGoal = nil
	monster.safeWaitUntil = 0
	--monster.humanoid.WalkSpeed = Config.Monster.PatrolSpeed\
	monster.lunging = false -- tốc độ giảm dần về PatrolSpeed ở stepSpeed
	monster.alertUntil = 0
	monster.model:SetAttribute("AlertUntil", nil)
	monster.model:SetAttribute("ChaseTarget", nil)
	refreshChasedBy(target)
	MonsterAI.ChaseEnded:Fire(monster.model)
end

-- Bắt được người này không: không bắt người nằm bò, đã chết hoặc đang miễn nhiễm (GDD 4.8)
local function catchable(p: Player): boolean
	local state = services.PlayerState.Get(p)
	return (state == "Alive" or state == "Hiding") and not scaring[p] and not services.KnockdownService.IsImmune(p)
		and os.clock() >= (ignoredUntil[p] or 0)
end

-- Quái khác đang dí người này (GDD v1.0 5.4: mỗi người chỉ 1 quái dí một lúc)
local function chasedByOther(monster: Monster, p: Player): boolean
	for _, other in monsters do
		if other ~= monster and other.target == p then
			return true
		end
	end
	return false
end

-- Hành vi riêng của loại quái có cho dí người này không (Alarm/Siren: luôn cho)
local function mayChase(monster: Monster, p: Player): boolean
	local behavior = behaviors[monster.kind]
	if behavior == nil or behavior.mayChase == nil or mode == "Alarm" or mode == "Siren" then
		return true
	end
	return behavior.mayChase(monster.model, p)
end

-- Bắt đầu dí, trừ khi người đó đang bị quái khác dí: khi đó tới chỗ người đó nghi ngờ (không dí cùng)
local function tryChase(monster: Monster, p: Player)
	local behavior = behaviors[monster.kind]
	if not mayChase(monster, p) and not (behavior and behavior.stareSpot) then
		return
	end
	if chasedByOther(monster, p) then
		local root = rootOf(p)
		if root and monster.state ~= "Suspicious" then
			monster.noisePos = root.Position
			monster.noiseSource = "other"
		end
		return
	end
	-- Vừa phát hiện: sững AlertSeconds (đứng im, quay mặt về người đó, không bắt) để người chơi kịp chạy,
	-- rồi stepSpeed tăng tốc từ 0. Alarm/Siren thì dí luôn.
	local fresh = monster.state == "Patrol" or monster.state == "Suspicious"
	local alert = tuning(monster, "AlertSeconds") or 0
	local alerting = fresh and alert > 0 and mode ~= "Alarm" and mode ~= "Siren"
	startChase(monster, p, if alerting then alert else nil)
	if alerting and monster.target == p and monster.alertUntil > 0 then
		stop(monster)
		monster.speed = 0
		monster.humanoid.WalkSpeed = 0
		print(`[MonsterAI] {monster.model.Name} sững {alert}s trước khi dí {p.Name}`)
	end
end

-- Đang sững (AlertSeconds): quay mặt về người bị dí
local function faceTarget(monster: Monster)
	local target = monster.target
	local root = if target then rootOf(target) else nil
	if root == nil then
		return
	end
	local here = monster.root.Position
	local face = Vector3.new(root.Position.X, here.Y, root.Position.Z)
	if (face - here).Magnitude > 0.5 then
		monster.root.CFrame = CFrame.lookAt(here, face)
	end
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
		monster.noiseSource = "lost"
		investigate(monster)
	else
		monster.quietAfterSearch = false
		monster.quietUntil = os.clock() + (tuning(monster, "LoseQuietSeconds") or tuning(monster, "CooldownSeconds"))
		monster.rejoin = true
		setState(monster, "Patrol")
	end
end

-- Khoảng cách từ pos tới khu an toàn gần nhất (mép part SafeZone), math.huge nếu không có
local function safeDistance(pos: Vector3): number
	local best = math.huge
	for _, zone in services.WorldService.Tagged("SafeZone") do
		if zone:IsA("BasePart") then
			local localPos = zone.CFrame:PointToObjectSpace(pos)
			local half = zone.Size / 2
			local clamped = Vector3.new(
				math.clamp(localPos.X, -half.X, half.X),
				math.clamp(localPos.Y, -half.Y, half.Y),
				math.clamp(localPos.Z, -half.Z, half.Z)
			)
			best = math.min(best, (localPos - clamped).Magnitude)
		end
	end
	return best
end

-- pos nằm trong khu an toàn thì trả về chỗ ngay ngoài mặt hộp gần nhất (SAFE_EDGE_MARGIN stud), không thì nil
local function outsideSafe(pos: Vector3): Vector3?
	for _, zone in services.WorldService.Tagged("SafeZone") do
		if zone:IsA("BasePart") and zone:IsDescendantOf(workspace) then
			local p = zone.CFrame:PointToObjectSpace(pos)
			local half = zone.Size / 2
			if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then
				local out: Vector3
				if half.X - math.abs(p.X) <= half.Z - math.abs(p.Z) then
					out = Vector3.new((if p.X < 0 then -1 else 1) * (half.X + SAFE_EDGE_MARGIN), p.Y, p.Z)
				else
					out = Vector3.new(p.X, p.Y, (if p.Z < 0 then -1 else 1) * (half.Z + SAFE_EDGE_MARGIN))
				end
				return zone.CFrame:PointToWorldSpace(out)
			end
		end
	end
	return nil
end

-- Quay mặt quái (giữ thẳng đứng) về phía pos
local function faceTowards(monster: Monster, pos: Vector3)
	local here = monster.root.Position
	local face = Vector3.new(pos.X, here.Y, pos.Z)
	if (face - here).Magnitude > 0.1 then
		monster.root.CFrame = CFrame.lookAt(here, face)
	end
end

-- Người trong khu an toàn gần quái nhất (trong SightRange), khi quái đang cách khu an toàn ≤ SafeZoneStareRange
local function safeStareTarget(monster: Monster): Player?
	local range = tuning(monster, "SafeZoneStareRange")
	local here = monster.root.Position
	if type(range) ~= "number" or safeDistance(here) > range then
		return nil
	end
	local sight = tuning(monster, "SightRange") or 60
	local best: Player? = nil
	local bestDistance = math.huge
	for _, p in Players:GetPlayers() do
		local root = rootOf(p)
		if root and services.WorldService.IsSafe(root.Position) then
			local distance = (root.Position - here).Magnitude
			if distance <= sight and distance < bestDistance then
				best, bestDistance = p, distance
			end
		end
	end
	return best
end

-- Đi tuần tới gần khu an toàn mà có người ở trong: dừng, quay mặt nhìn người đó SafeZoneStareSeconds giây rồi đi
-- tiếp từ điểm tuyến gần nhất; mỗi con cách nhau SafeZoneStareCooldown giây (Thành 15/12).
-- Trả về true khi đang đứng nhìn (think không cho đi tuần).
local function safeStare(monster: Monster): boolean
	local now = os.clock()
	if monster.stareUntil > 0 then
		local target = monster.stareTarget
		local root = if target then rootOf(target) else nil
		if now < monster.stareUntil and root then
			faceTowards(monster, root.Position)
			return true
		end
		monster.stareUntil = 0
		monster.stareTarget = nil
		monster.rejoin = true -- đi tiếp từ điểm tuyến gần nhất
		return false
	end
	local seconds = tuning(monster, "SafeZoneStareSeconds")
	if type(seconds) ~= "number" or seconds <= 0 or now < monster.stareCooldownUntil then
		return false
	end
	local target = safeStareTarget(monster)
	local root = if target then rootOf(target) else nil
	if target == nil or root == nil then
		return false
	end
	monster.stareUntil = now + seconds
	monster.stareTarget = target
	monster.stareCooldownUntil = now + seconds + (tuning(monster, "SafeZoneStareCooldown") or 0)
	stop(monster)
	faceTowards(monster, root.Position)
	print(`[MonsterAI] {monster.model.Name} đi tuần gần khu an toàn: đứng nhìn {target.Name} {seconds} giây`)
	return true
end

-- Kẹt lúc dí: ChaseStuckGiveUp giây không nhích được CHASE_PROGRESS_MOVE stud cũng không lại gần người bị dí
-- (không có đường, người đứng trên bục cao...). Bỏ dí, về tuyến luôn (không lục), và bỏ qua người đó
-- GiveUpIgnoreSeconds để không quay lại dí ngay. reason: bỏ dí vì lý do khác (tới gần khu an toàn), in thường thay vì cảnh báo.
local function giveUpChase(monster: Monster, target: Player, reason: string?)
	if reason then
		print(`[MonsterAI] {monster.model.Name} {reason} lúc dí {target.Name}: bỏ dí, về tuyến`)
	else
		warn(`[MonsterAI] {monster.model.Name} kẹt {tuning(monster, "ChaseStuckGiveUp")} giây lúc dí {target.Name}: bỏ dí, về tuyến`)
	end
	endChase(monster)
	monster.giveUpUntil[target] = os.clock() + (tuning(monster, "GiveUpIgnoreSeconds") or 0)
	monster.noisePos = nil
	monster.searchUntil = 0
	monster.quietAfterSearch = false
	stop(monster)
	monster.rejoin = true
	setState(monster, "Patrol")
end

-- Bắt và rời đi

-- Rời chỗ vừa bắt: đi tới điểm tuyến xa nhất, bỏ qua mắt và tai trong CooldownSeconds.
-- Tới nơi trước khi hết giờ thì đi tiếp tuyến (vẫn yên); hết giờ thì về Patrol.
local function startLeave(monster: Monster, catchPos: Vector3, caught: Player)
	monster.quietUntil = os.clock() + (tuning(monster, "CatchQuietSeconds") or tuning(monster, "CooldownSeconds"))
	monster.noisePos = nil
	monster.searchUntil = 0
	monster.quietAfterSearch = false
	monster.rejoin = false
	setState(monster, "Leave")
	if tuning(monster, "CatchAwayRange") and services.PlayerState.Get(caught) == "Downed" then
		monster.avoidPlayer = caught
		monster.avoidPos = catchPos
		monster.avoidUntil = 0 -- onRevived đặt lại khi người đó đứng dậy
	end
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
	-- Giới hạn số lần bị bắt (GDD v1.0 5.4): đủ CatchLimit lần trong CatchWindowSeconds thì mọi quái bỏ qua
	-- người này CatchIgnoreSeconds
	local m = Config.Monster
	local now = os.clock()
	local log = catchLog[p] or {}
	catchLog[p] = log
	table.insert(log, now)
	while #log > 0 and now - log[1] > m.CatchWindowSeconds do
		table.remove(log, 1)
	end
	owedIgnore[p] = #log >= m.CatchLimit
	if #log >= m.CatchLimit then
		ignoredUntil[p] = now + m.CatchScareSeconds + m.CatchIgnoreSeconds
		table.clear(log)
		print(`[MonsterAI] {p.Name} bị bắt {m.CatchLimit} lần trong {m.CatchWindowSeconds} giây: quái bỏ qua {m.CatchIgnoreSeconds} giây`)
	end
	if root then
		-- Xóa vận tốc trước khi neo: part neo vẫn giữ vận tốc cũ, Humanoid tưởng còn chạy nên kẹt animation chạy
		root.AssemblyLinearVelocity = Vector3.zero
		root.Anchored = true
		local here = monster.root.Position
		local face = Vector3.new(catchPos.X, here.Y, catchPos.Z)
		-- (20/12) Quái có attribute CatchStandoff (stud): lùi ra cách người bị bắt đúng chừng đó (không lùi xuyên tường).
		-- Clip hù của Guard/Intruder chồm mặt tới trước, CatchCamera đặt camera giữa mặt quái và người: cần chỗ trống
		local standoff = monster.model:GetAttribute("CatchStandoff")
		local away = Vector3.new(here.X - catchPos.X, 0, here.Z - catchPos.Z)
		if typeof(standoff) == "number" and away.Magnitude > 0.05 and away.Magnitude < standoff then
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { monster.model, p.Character :: Instance }
			local from = Vector3.new(catchPos.X, here.Y, catchPos.Z)
			local want = standoff
			local hit = workspace:Raycast(from, away.Unit * (standoff + 1.5), params)
			if hit then
				want = math.min(standoff, (hit.Position - from).Magnitude - 1.5)
			end
			if want > away.Magnitude then
				here = from + away.Unit * want
				monster.root.AssemblyLinearVelocity = Vector3.zero
			end
		end
		if (face - here).Magnitude > 0.1 then
			monster.root.CFrame = CFrame.lookAt(here, face)
		end
	end
	local behavior = behaviors[monster.kind]
	if behavior and behavior.onCatch then
		behavior.onCatch(monster.model, p, catchPos)
	end
	local seconds = Config.Monster.CatchScareSeconds
	-- Gửi kèm CFrame gốc quái sau khi đặt (onCatch có thể dời, vd Shade lùi ra hù từ xa): CatchCamera dùng để khớp
	-- hướng camera với hướng clip hù khi vị trí quái sang máy người chơi trễ (lag, 21/12)
	Net.FireClient("Fx", p, "Caught", monster.model, seconds, monster.root.CFrame)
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
			startLeave(monster, catchPos, p)
		end
	end)
end

-- Người bị bắt đứng dậy. Lúc nằm bò quái vốn không bắt, nên CatchIgnoreSeconds và CatchAwaySeconds tính từ đây (28/12).
-- Trận boss giữ như cũ: đã cân bằng theo SelfReviveSeconds
local function onRevived(p: Player)
	local owed = owedIgnore[p]
	owedIgnore[p] = nil
	if p:GetAttribute("BossIn") == true then
		return
	end
	local now = os.clock()
	if owed then
		ignoredUntil[p] = now + Config.Monster.CatchIgnoreSeconds
		print(`[MonsterAI] {p.Name} đứng dậy: quái bỏ qua {Config.Monster.CatchIgnoreSeconds} giây`)
	end
	local root = rootOf(p)
	for _, monster in monsters do
		if monster.avoidPlayer == p then
			local untilTime = now + (tuning(monster, "CatchAwaySeconds") or 0)
			monster.avoidUntil = untilTime
			monster.avoidPos = if root then root.Position else monster.avoidPos
			monster.giveUpUntil[p] = math.max(monster.giveUpUntil[p] or 0, untilTime)
		end
	end
end

-- Mỗi frame khi đang dí: đủ gần thì bắt ngay, không chờ nhịp think (tránh ủi vào người).
-- Dùng kết quả look() gần nhất (cũ tối đa SenseSeconds): người khuất sau tường thì không bắt.
local function checkCatch(monster: Monster)
	local target = monster.target
	if monster.state ~= "Chase" or target == nil or monster.seen ~= target then
		return
	end
	local targetRoot = rootOf(target)
	if targetRoot and catchable(target) and mayChase(monster, target) -- đang đứng nhìn người trong vùng cấm thì không bắt với vào
		and (targetRoot.Position - monster.root.Position).Magnitude <= tuning(monster, "CatchRange") then -- (20/12) theo loại quái: Shade hù từ xa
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
	local spotted = monster.spotted
	if spotted and spotted ~= monster.target and seen ~= monster.target and not chasedByOther(monster, spotted)
		and mayChase(monster, spotted) then
		startChase(monster, spotted) -- người cũ khuất mà phát hiện người khác thì đổi sang người đó
	end
	local target = monster.target :: Player
	local targetRoot = rootOf(target)
	-- (17/12) Dí quá ChaseMaxSeconds (12 → 20 giây theo task): bỏ dí, đứng yên ChaseGiveUpPause giây rồi về tuyến
	-- (17/12) Chạy về nhà an toàn (SetRelentless): dí không ngừng, luôn biết chỗ người đó. Người đó vào khu an toàn,
	-- gục hoặc hết bắt được thì thả ra, về tuyến ngay (không chờ, không bỏ qua) để NightDirector giao người khác
	if monster.relentless then
		if targetRoot == nil or not catchable(target) or services.WorldService.IsSafe(targetRoot.Position) then
			print(`[MonsterAI] {monster.model.Name} thôi dí {target.Name} (về nhà an toàn / gục): chờ giao người khác`)
			endChase(monster)
			stop(monster)
			monster.rejoin = true
			setState(monster, "Patrol")
			return
		end
		monster.lastSeenPos = targetRoot.Position
		monster.lastSeenAt = now
	end
	local maxChase = byTasks(m.ChaseMaxSeconds)
	if not monster.relentless and now - monster.chaseStartedAt >= maxChase and monster.safeWaitUntil == 0 then
		giveUpChase(monster, target, `dí quá {math.floor(maxChase + 0.5)} giây`)
		monster.pauseUntil = now + m.ChaseGiveUpPause
		return
	end
	if now < monster.alertUntil then
		-- Đang sững: chưa đi, chưa bắt; giữ mốc thấy / tiến triển để không tính là mất dấu hay kẹt
		monster.chaseAnchor = monster.root.Position
		monster.chaseProgressAt = now
		if targetRoot and seen == target then
			monster.lastSeenPos = targetRoot.Position
			monster.lastSeenAt = now
		end
		return
	end
	if not mayChase(monster, target) then
		-- Người đứng trong vùng cấm (vd Shade: trong đèn): tới stareSpot đứng nhìn BlockedStareSeconds giây rồi về tuyến
		local behavior = behaviors[monster.kind]
		local spot = if behavior and behavior.stareSpot then behavior.stareSpot(monster.model, target) else nil
		local stare = tuning(monster, "BlockedStareSeconds")
		if spot == nil or type(stare) ~= "number" then
			loseTrack(monster, "ra khỏi vùng được dí")
			return
		end
		monster.chaseProgressAt = now
		local here = monster.root.Position
		if monster.safeWaitUntil == 0 and Vector3.new(spot.X - here.X, 0, spot.Z - here.Z).Magnitude > STARE_SPOT_REACH then
			local goal = monster.chaseGoal
			if goal == nil or (spot - goal).Magnitude >= m.RepathMinMove then
				monster.chaseGoal = spot
				MonsterAI.MoveTo(monster.model, spot)
			end
			return
		end
		if monster.safeWaitUntil == 0 then
			monster.safeWaitUntil = now + stare
			monster.chaseGoal = nil
			stop(monster)
			print(`[MonsterAI] {monster.model.Name} đứng ngoài nhìn {target.Name} {stare} giây (không vào được)`)
		end
		if targetRoot then
			faceTowards(monster, targetRoot.Position)
		end
		if now >= monster.safeWaitUntil then
			giveUpChase(monster, target, `đứng nhìn {stare} giây không bắt được`)
		end
		return
	end
	-- Quái tới gần nhà an toàn (41, 42, 33): đứng yên nhìn người đó SafeZoneStareSeconds giây (Thành 15/12) rồi bỏ dí,
	-- về tuyến, bỏ qua người đó GiveUpIgnoreSeconds (Thành 14/12)
	local nearSafe = tuning(monster, "SafeZoneGiveUpDistance")
	if type(nearSafe) == "number" and not monster.relentless and safeDistance(monster.root.Position) <= nearSafe then
		local stare = tuning(monster, "SafeZoneStareSeconds") or 0
		monster.chaseProgressAt = now -- đứng nhìn không tính là kẹt
		if monster.safeWaitUntil == 0 then
			monster.safeWaitUntil = now + stare
			monster.chaseGoal = nil
			stop(monster)
		end
		local face = if targetRoot then targetRoot.Position else monster.lastSeenPos
		if face then
			faceTowards(monster, face)
		end
		if now >= monster.safeWaitUntil then
			giveUpChase(monster, target, `tới gần khu an toàn ({nearSafe} stud), đứng nhìn {stare} giây`)
		end
		return
	end
	if targetRoot and services.WorldService.IsSafe(targetRoot.Position) then
		-- Người chạy vào khu an toàn: đứng ngoài SafeZoneWaitSeconds (GDD 4.10) rồi bỏ đi; ra lại thì dí tiếp
		local wait = tuning(monster, "SafeZoneWaitSeconds") or 0
		monster.chaseProgressAt = now -- đứng chờ ngoài khu an toàn không tính là kẹt
		if monster.safeWaitUntil == 0 and wait > 0 then
			monster.safeWaitUntil = now + wait
			monster.chaseGoal = nil
			stop(monster)
			print(`[MonsterAI] {monster.model.Name} đứng ngoài khu an toàn chờ {target.Name} {wait} giây`)
		end
		if now >= monster.safeWaitUntil then
			loseTrack(monster, "vào khu an toàn")
		end
		return
	end
	monster.safeWaitUntil = 0
	local here = monster.root.Position
	local towards = if targetRoot then targetRoot.Position else monster.lastSeenPos
	local gap = if towards then (towards - here).Magnitude else math.huge
	if monster.breaching or (here - monster.chaseAnchor).Magnitude >= CHASE_PROGRESS_MOVE
		or gap < monster.chaseBest - CHASE_PROGRESS_CLOSER then
		monster.chaseAnchor = here
		monster.chaseBest = gap
		monster.chaseProgressAt = now
	elseif now - monster.chaseProgressAt >= (tuning(monster, "ChaseStuckGiveUp") or math.huge) then
		giveUpChase(monster, target)
		return
	end
	local visible = seen == target and targetRoot ~= nil
	if targetRoot and alarmReveals(target) then
		visible = true -- Báo động / còi: quái biết chỗ người đang bị dí, trừ khi người đó đã khuất trong chỗ trốn
	end
	-- Khuất mắt (sau gốc cây, góc tường) nhưng còn trong vòng nghe và đang di chuyển: nghe bước chân, vẫn biết chỗ
	local hearRadius = tuning(monster, "HearRadius")
	if not visible and targetRoot and hearRadius and not services.HidingService.IsHidden(target) then
		local v = targetRoot.AssemblyLinearVelocity
		local radius = hearRadiusFor(monster, target:GetAttribute("MoveMode"), target) :: number
		local offset = targetRoot.Position - monster.root.Position
		if Vector3.new(v.X, 0, v.Z).Magnitude > 1 and inHearRange(monster, offset, radius) then
			visible = true
		end
	end
	if visible then
		monster.lastSeenPos = (targetRoot :: BasePart).Position
		monster.lastSeenAt = now
	end
	if visible and seen == target and catchable(target)
		and ((targetRoot :: BasePart).Position - monster.root.Position).Magnitude <= tuning(monster, "CatchRange") then
		catch(monster, target) -- thường checkCatch đã bắt trước ở Heartbeat
		return
	end
	local lastSeenPos = monster.lastSeenPos
	local loseAfter = tuning(monster, "LoseTrackSeconds")
	if lastSeenPos == nil or now - monster.lastSeenAt >= loseAfter then
		loseTrack(monster, `không thấy {loseAfter} giây`)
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
		if root and alarmReveals(p) and not services.WorldService.IsSafe(root.Position)
			and os.clock() >= (monster.giveUpUntil[p] or 0) then
			local distance = (root.Position - monster.root.Position).Magnitude
			if distance < bestDistance then
				best, bestDistance = p, distance
			end
		end
	end
	return best
end


local function think(monster: Monster)
	if os.clock() < monster.pauseUntil then
		stop(monster) -- vừa bỏ dí vì dí quá lâu: đứng yên, không nhìn không nghe
		return
	end
	local state = monster.state
	local quiet = os.clock() < monster.quietUntil
	if monster.spotted and (state == "Patrol" or state == "Suspicious") and not quiet then
		tryChase(monster, monster.spotted)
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
		elseif not safeStare(monster) then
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
	local now = os.clock()
	local elapsed: number
	if monster.state == "Patrol" and now < monster.dwellUntil and monster.goal == nil then
		elapsed = (monster.routeDwell[monster.dwellIndex] or 0) - (monster.dwellUntil - now) -- đứng nhìn ở điểm Dung
	elseif monster.state ~= "Suspicious" or monster.searchUntil == 0 or monster.goal ~= nil then
		return
	else
		elapsed = tuning(monster, "SearchSeconds") - (monster.searchUntil - now)
	end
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
	-- Đi tuần dùng bán kính lớn (không cọ tường); dí, hoặc tuần không ra đường thì dùng bán kính thường
	local paths = if monster.state == "Chase" then { monster.path, monster.jumpPath }
		else { monster.patrolPath, monster.path, monster.jumpPath }
	for _, path in paths do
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
		if monster.state ~= "Chase" then
			monster.pathFails += 1
		end
		stop(monster)
		return
	end
	monster.pathFails = 0
	monster.waypoints = found:GetWaypoints()
	monster.index = if #monster.waypoints > 1 then 2 else 1 -- waypoint 1 là chỗ đang đứng
	monster.lastProgressPos = monster.root.Position
	monster.stuckTime = 0
	monster.approachIndex = 0
	drawPath(monster)
end

-- Thân quái (cỡ model) đặt chân ở `foot` có chạm vật cản không
local function bodyFits(monster: Monster, foot: Vector3, size: Vector3): boolean
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { monster.model }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = true
	-- nhấc khỏi sàn 0,6 stud (bậc thấp, mép vỉa hè không tính là cản)
	local box = Vector3.new(size.X, math.max(size.Y - 0.6, 1), size.X)
	return #workspace:GetPartBoundsInBox(CFrame.new(foot + Vector3.new(0, 0.6 + box.Y / 2, 0)), box, params) == 0
end

-- Chỗ đặt chân thật khi dịch chuyển lúc kẹt: phải có sàn rắn (CanCollide) ngay dưới `spot`, và sàn đó không cao
-- hơn chỗ đang đứng (footY) quá StuckHopMaxRise, không thấp hơn quá MaxDropHeight. Chặn trường hợp đặt quái lên
-- mái nhà, nóc tủ, hoặc rơi xuống tầng dưới. Trả về điểm trên mặt sàn, nil nếu chỗ đó không đứng được.
local function groundedSpot(spot: Vector3, footY: number): Vector3?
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
	params.RespectCanCollide = true
	local hit = workspace:Raycast(spot + Vector3.new(0, STUCK_HOP_PROBE_UP, 0),
		Vector3.new(0, -(STUCK_HOP_PROBE_UP + STUCK_HOP_PROBE_DOWN), 0), params)
	if hit == nil then
		return nil
	end
	local rise = hit.Position.Y - footY
	if rise > Config.Monster.StuckHopMaxRise or -rise > Config.Monster.MaxDropHeight then
		return nil
	end
	return hit.Position
end

-- Chỗ dịch chuyển khi kẹt: đi dọc đường đang đi từng STUCK_HOP_STEP stud, lấy chỗ GẦN NHẤT (ít nhất
-- STUCK_HOP_MIN, tối đa StuckHopMax stud) có sàn dưới chân (groundedSpot) mà thân quái đứng lọt.
-- Không có thì về waypoint đang nhắm như cũ, nếu waypoint đó cũng ở trên mặt đất.
local function stuckHop(monster: Monster, avoid: Vector3?, avoidRadius: number): (Vector3?, number)
	local waypoints = monster.waypoints
	local size = monster.model:GetExtentsSize()
	local width = math.max(math.min(size.X, size.Z), 1)
	local body = Vector3.new(width, size.Y, width)
	local here = monster.root.Position
	local from = groundBelow(here)
	local travelled = 0
	local maxHop = Config.Monster.StuckHopMax
	for i = monster.index, #waypoints do
		local to = waypoints[i].Position
		local segment = to - from
		local length = segment.Magnitude
		local d = STUCK_HOP_STEP
		while d <= length do
			local spot = from + segment * (d / length)
			local total = travelled + d
			if total > maxHop then
				return nil, i
			end
			if total >= STUCK_HOP_MIN then
				local ground = groundedSpot(spot, here.Y - monster.humanoid.HipHeight - monster.root.Size.Y / 2)
				-- không dịch chuyển vào khu an toàn (Thành 15/12: Guard kẹt ở cửa nhà 41 bị đặt vào trong nhà)
				if ground and bodyFits(monster, ground, body) and not services.WorldService.IsSafe(ground)
					and (avoid == nil or (ground - avoid).Magnitude >= avoidRadius) then
					return ground, i
				end
			end
			d += STUCK_HOP_STEP
		end
		travelled += length
		from = to
	end
	return nil, monster.index
end

-- Kẹt: tính lại đường; kẹt quá StuckRetries lần thì dịch chuyển một đoạn ngắn nhất dọc đường (stuckHop)
local function onStuck(monster: Monster)
	monster.stuckCount += 1
	monster.stuckTime = 0
	local waypoint = monster.waypoints[monster.index]
	if monster.stuckCount > Config.Monster.StuckRetries and waypoint then
		local here = monster.root.Position
		-- Đang dí: không đặt quái sát người bị dí hơn ChaseHopMinPlayerDistance (dịch chuyển xong bắt ngay là bắt oan)
		local prey = if monster.state == "Chase" and monster.target then rootOf(monster.target) else nil
		local avoid = if prey then prey.Position else nil
		local avoidRadius = tuning(monster, "ChaseHopMinPlayerDistance") or 0
		local spot, index = stuckHop(monster, avoid, avoidRadius)
		local target = spot
			or groundedSpot(waypoint.Position, here.Y - monster.humanoid.HipHeight - monster.root.Size.Y / 2)
		if target and avoid and spot == nil and (target - avoid).Magnitude < avoidRadius then
			target = nil
		end
		if target and spot == nil and services.WorldService.IsSafe(target)
			and not services.WorldService.IsSafe(here) then
			target = nil -- waypoint đang nhắm nằm trong khu an toàn: không dịch chuyển vào
		end
		if target == nil then
			-- Không có chỗ nào trên mặt đất để đặt (mọi chỗ đều là mái, nóc vật, hoặc lơ lửng): không dịch chuyển,
			-- tính lại đường. Không xóa stuckCount: kẹt mãi thì ChaseStuckGiveUp / RejoinStuckSeconds xử lý.
			warn(`[MonsterAI] {monster.model.Name} kẹt ở {here}, không có chỗ trên mặt đất để dịch chuyển, tính lại đường`)
			task.spawn(computePath, monster)
			return
		end
		warn(`[MonsterAI] {monster.model.Name} kẹt ở {here}, dịch chuyển {math.floor((target - here).Magnitude * 10) / 10} stud`)
		monster.model:PivotTo(CFrame.new(target + Vector3.new(0, monster.humanoid.HipHeight + monster.root.Size.Y / 2, 0))
			* monster.root.CFrame.Rotation)
		monster.stuckCount = 0
		monster.index = if spot then index else monster.index + 1
		monster.lastProgressPos = target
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

-- Cửa 2 cánh tách thành 2 Model cùng tên, cùng cha (vd CuaTren_2 hội trường 12, CuaChinh nhà ăn): cánh kia nếu
-- đang đóng. Chỉ phá một cánh thì lối còn nửa cửa (~2,7 stud), quái cạ cánh đóng rồi kẹt.
local function twinDoors(door: Instance): { Instance }
	local list: { Instance } = {}
	local parent = door.Parent
	if parent == nil or not door:IsA("PVInstance") then
		return list
	end
	local here = door:GetPivot().Position
	for _, other in parent:GetChildren() do
		if other ~= door and other.Name == door.Name and other:IsA("PVInstance")
			and CollectionService:HasTag(other, "Door")
			and (other:GetPivot().Position - here).Magnitude <= TWIN_DOOR_RANGE
			and services.DoorService.IsClosed(other) then
			table.insert(list, other)
		end
	end
	return list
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
		for _, twin in twinDoors(door) do
			task.spawn(services.DoorService.Breach, twin) -- mở cùng lúc cánh kia của cửa 2 cánh
		end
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

-- Tốc độ theo loại quái (Config.<Kind> đè Config.Monster). Dí: tăng nhanh tới ChaseStartSpeed (mặc định
-- bằng PatrolSpeed) rồi tăng đều tới ChaseSpeed trong ChaseRampSeconds. Guard: tuần 8, dí 16 → 23 (GDD 4.10).
local function stepSpeed(monster: Monster, dt: number)
	local m = Config.Monster
	local velocity = monster.root.AssemblyLinearVelocity
	local actual = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	local speed = math.min(monster.speed, actual + SPEED_SLACK)
	local patrolSpeed = tuning(monster, "PatrolSpeed")
	local chaseSpeed = tuning(monster, "ChaseSpeed")
	local chaseStart = tuning(monster, "ChaseStartSpeed") or patrolSpeed
	local chasing = monster.state == "Chase"
	local top = if chasing then chaseSpeed else patrolSpeed
	if speed < top then
		local fastUntil = if chasing then chaseStart else patrolSpeed
		local accel = if speed < fastUntil or monster.lunging
			then m.StartAcceleration
			else (chaseSpeed - chaseStart) / tuning(monster, "ChaseRampSeconds")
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
	if target == nil then -- đường rỗng / chỉ số vượt (lỗi lặp mỗi khung, Tiến 19/12): dừng, lượt sau tìm đường lại
		stop(monster)
		return
	end
	if monster.index == last and flatDistance(target.Position, pos) <= m.ArriveDistance then
		stop(monster) -- tới nơi
		return
	end
	-- Đang ở trong khu an toàn mà đích cũng ở trong (lọt vào bằng cách nào đó): đổi đích ra ngoài mép (Thành 15/12)
	if services.WorldService.IsSafe(pos) and monster.goal and services.WorldService.IsSafe(monster.goal) then
		local out = outsideSafe(pos)
		if out then
			MonsterAI.MoveTo(monster.model, out)
			return
		end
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

	-- Ngoài lúc dí: có đường mà RejoinStuckSeconds giây không nhích khỏi chỗ cũ REJOIN_MOVE stud thì dịch chuyển về tuyến
	if monster.state ~= "Chase" then
		if (pos - monster.moveAnchor).Magnitude >= REJOIN_MOVE then
			monster.moveAnchor = pos
			monster.moveStuckTime = 0
		else
			monster.moveStuckTime += dt
		end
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
		-- đích trong khu an toàn (vd nghe ồn trong nhà 41): đi tới ngay ngoài mép thay vì vào trong
		local outside = outsideSafe(goal)
		if outside == nil or services.WorldService.IsSafe(outside) then
			warn(`[MonsterAI] {model.Name} không đi vào khu an toàn`)
			return
		end
		goal = outside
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


-- Người chơi đang đứng ngoài trời (không có mái phía trên): bật đèn pin ngoài trời bị thấy từ xa hơn
local function outdoors(root: BasePart, character: Model): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	return workspace:Raycast(root.Position, Vector3.new(0, OUTDOOR_PROBE, 0), params) == nil
end

-- Giây phải thấy liên tục trước khi phát hiện người này (GDD 4.10): vùng sáng nhanh hơn, đi chậm lâu hơn,
-- chia cho Detection.Multiplier (Đêm 1, sanity thấp, khoá 5h, nhóm đông).
local function seeSeconds(monster: Monster, p: Player, root: BasePart): number
	local base = tuning(monster, "NoticeSeconds")
	local lit = services.LightingService and services.LightingService.IsLit(root.Position)
	if lit then
		base *= tuning(monster, "LitNoticeFactor") or 1
	elseif p:GetAttribute("MoveMode") == "Slow" then
		base *= tuning(monster, "SlowNoticeFactor") or 1
	end
	if #Players:GetPlayers() == 1 then
		base *= tuning(monster, "SoloNoticeMultiplier") or 1 -- chơi một mình: quái chậm phát hiện hơn
	end
	return base / math.max(services.Detection.Multiplier(monster.model, p), 0.01)
end

-- Mắt quái. Trả người gần nhất đang trong tầm nhìn (dùng cho dí, bắt, mất dấu) và ghi monster.spotted là
-- người đã bị PHÁT HIỆN (dùng để bắt đầu dí). Loại quái không có NoticeSeconds: thấy là phát hiện, tầm nhìn
-- nhân Detection.Multiplier (như cũ). Có NoticeSeconds (Guard): tầm nhìn cố định, gần dưới InstantRange thì
-- phát hiện ngay, xa hơn phải thấy liên tục seeSeconds(); khuất giữa chừng thì tính lại từ đầu.
-- Vẽ debug nón nhìn (/debug draw vision on) và vòng nghe, vòng chạm (/debug draw hear on) của quái.
-- look() gọi mỗi nhịp; /debug monster off (quái đứng im) cũng gọi để vẫn thấy nón và vòng.
local function drawSenses(monster: Monster, coneColor: Color3)
	local m = Config.Monster
	local eye = monster.root.Position + Vector3.new(0, monster.eyeHeight, 0)
	services.DebugDraw.Cone("vision", eye, monster.root.CFrame.LookVector, tuning(monster, "SightAngle"),
		tuning(monster, "SightRange"), coneColor, m.SenseSeconds + 0.05)
	if not services.DebugDraw.IsOn("hear") then
		return
	end
	-- vòng nghe 360° (hồng: người chạy, cam: đi bộ, vàng: đi chậm) và vòng chạm (đỏ); cầu mờ dùng lại theo quái
	-- (DebugDraw.SoftSphere): không chớp, nhìn xuyên qua được
	local feet = monster.root.Position
	local seconds = m.SenseSeconds * 3
	local model = monster.model
	local height = tuning(monster, "HearHeight")
	local hearRadius = tuning(monster, "HearRadius")
	if typeof(hearRadius) == "number" then
		local run = tuning(monster, "HearRadiusRun")
		if typeof(run) == "number" and run ~= hearRadius then
			services.DebugDraw.SoftSphere("hear", model, "run", feet, run, HEAR_RUN_COLOR, seconds, height)
		end
		services.DebugDraw.SoftSphere("hear", model, "walk", feet, hearRadius, HEAR_COLOR, seconds, height)
		local slow = tuning(monster, "HearRadiusSlow")
		if typeof(slow) == "number" then
			services.DebugDraw.SoftSphere("hear", model, "slow", feet, slow, HEAR_SLOW_COLOR, seconds, height)
		end
	end
	local touchRadius = tuning(monster, "TouchRadius")
	if typeof(touchRadius) == "number" then
		services.DebugDraw.SoftSphere("hear", model, "touch", feet, touchRadius, SEEN_COLOR, seconds)
	end
end

-- Kẹt không về được tuyến (RejoinFailLimit lần liền không tìm ra đường, hoặc có đường mà RejoinStuckSeconds giây
-- không nhích khỏi chỗ cũ REJOIN_MOVE stud): dịch chuyển về điểm tuyến gần nhất mà không người chơi nào nhìn thấy
-- và cách mọi người chơi ít nhất TeleportMinPlayerDistance. Chưa có điểm như vậy thì thử lại sau REJOIN_RETRY giây.
local function rejoinIfStuck(monster: Monster)
	if monster.state == "Chase" then
		monster.pathFails = 0
		monster.moveStuckTime = 0
		return
	end
	if monster.pathFails < (tuning(monster, "RejoinFailLimit") or math.huge)
		and monster.moveStuckTime < (tuning(monster, "RejoinStuckSeconds") or math.huge) then
		return
	end
	local now = os.clock()
	if now < monster.rejoinTryAt then
		return
	end
	monster.rejoinTryAt = now + REJOIN_RETRY
	local behavior = behaviors[monster.kind]
	local points = if behavior and behavior.rejoinPoints then behavior.rejoinPoints(monster.model) else monster.route
	if points == nil or #points == 0 then
		monster.pathFails = 0
		monster.moveStuckTime = 0
		return -- không có tuyến để về
	end
	local minDistance = tuning(monster, "TeleportMinPlayerDistance") or 0
	local exclude: { Instance } = {}
	for model in monsters do
		table.insert(exclude, model)
	end
	local eyes: { Vector3 } = {}
	for _, p in Players:GetPlayers() do
		local character = p.Character
		local root = rootOf(p)
		if character and root then
			table.insert(exclude, character)
			local head = character:FindFirstChild("Head")
			table.insert(eyes, if head and head:IsA("BasePart") then head.Position else root.Position)
		end
	end
	local here = monster.root.Position
	local best: Vector3? = nil
	local bestDistance = math.huge
	for _, point in points do
		local ground = groundBelow(point + Vector3.new(0, 2, 0))
		local distance = (ground - here).Magnitude
		if distance < bestDistance and not services.WorldService.IsSafe(ground) then
			local body = ground + Vector3.new(0, 3, 0)
			local hidden = true
			for _, eye in eyes do
				if (eye - body).Magnitude < minDistance or lineOfSight(eye, body, monster.model, exclude) then
					hidden = false
					break
				end
			end
			if hidden then
				best, bestDistance = ground, distance
			end
		end
	end
	if best == nil then
		warn(`[MonsterAI] {monster.model.Name} kẹt không về được tuyến, chưa có điểm tuyến khuất mắt người chơi, {REJOIN_RETRY} giây nữa thử lại`)
		return
	end
	local reason = if monster.pathFails >= (tuning(monster, "RejoinFailLimit") or math.huge)
		then `{monster.pathFails} lần không tìm được đường`
		else `{math.floor(monster.moveStuckTime)} giây không nhích được`
	warn(`[MonsterAI] {monster.model.Name} kẹt ở {here} ({reason}): dịch chuyển về tuyến {best}`)
	stop(monster)
	monster.model:PivotTo(CFrame.new(best + Vector3.new(0, monster.humanoid.HipHeight + monster.root.Size.Y / 2, 0))
		* monster.root.CFrame.Rotation)
	monster.pathFails = 0
	monster.moveStuckTime = 0
	monster.moveAnchor = best
	monster.lastProgressPos = best
	monster.stuckCount = 0
	monster.noisePos = nil
	monster.searchUntil = 0
	monster.rejoin = true
	if monster.state ~= "Leave" then
		setState(monster, "Patrol")
	end
end

local function look(monster: Monster): Player?
	local m = Config.Monster
	local eye = monster.root.Position + Vector3.new(0, monster.eyeHeight, 0)
	local forward = monster.root.CFrame.LookVector
	local sightRange = tuning(monster, "SightRange")
	local sightAngle = tuning(monster, "SightAngle")
	local minDot = math.cos(math.rad(sightAngle / 2))
	local delayed = tuning(monster, "NoticeSeconds") ~= nil
	local hearRadius = tuning(monster, "HearRadius")
	local touchRadius = tuning(monster, "TouchRadius")
	local quiet = os.clock() < monster.quietUntil
	local touched: Player? = nil
	local heard: Vector3? = nil

	local exclude: { Instance } = {}
	for model in monsters do
		table.insert(exclude, model)
	end

	local best: Player? = nil
	local bestDistance = math.huge
	local spotted: Player? = nil
	local spottedDistance = math.huge
	local visible: { [Player]: boolean } = {}
	for _, p in Players:GetPlayers() do
		local character = p.Character
		local root = rootOf(p)
		local state = services.PlayerState.Get(p)
		local exposed = (state == "Alive" or (state == "Hiding" and not services.HidingService.IsHidden(p)))
			and os.clock() >= (ignoredUntil[p] or 0)
			and os.clock() >= (monster.giveUpUntil[p] or 0) -- vừa bỏ dí người này vì kẹt (GiveUpIgnoreSeconds)
		if character and root and exposed and not services.WorldService.IsSafe(root.Position) then
			-- Cảm nhận gần 360° (GDD v1.0 5.1): người đi bộ/chạy trong vòng nghe thì quay về phía họ;
			-- ở trong vòng chạm quá TouchSeconds (kể cả đứng yên sau lưng) thì bắt luôn, không cần nhìn
			local flat = Vector3.new(root.Position.X - monster.root.Position.X, 0, root.Position.Z - monster.root.Position.Z).Magnitude
			if touchRadius and flat <= touchRadius and lineOfSight(eye, root.Position, character, exclude) then
				local held = (monster.touchTime[p] or 0) + m.SenseSeconds
				monster.touchTime[p] = held
				if held >= tuning(monster, "TouchSeconds") then
					touched = p
				end
			else
				monster.touchTime[p] = nil
			end
			if hearRadius then
				local moveMode = p:GetAttribute("MoveMode")
				local v = root.AssemblyLinearVelocity
				local moving = Vector3.new(v.X, 0, v.Z).Magnitude > 1
				local radius = hearRadiusFor(monster, moveMode, p) :: number
				if moving and inHearRange(monster, root.Position - monster.root.Position, radius)
					and (heard == nil or flat < (heard - monster.root.Position).Magnitude)
					and (m.HearThroughWalls or lineOfSight(eye, root.Position, character, exclude)) then
					heard = root.Position
				end
			end
			local head = character:FindFirstChild("Head")
			local target = if head and head:IsA("BasePart") then head.Position else root.Position
			local toTarget = target - eye
			local distance = toTarget.Magnitude
			local range = sightRange
			if not delayed then
				range = sightRange * services.Detection.Multiplier(monster.model, p)
			elseif services.FlashlightService.IsOn(p) and distance > sightRange and outdoors(root, character) then
				range = tuning(monster, "FlashlightSightRange") or sightRange
			end
			-- Đang dí người này thì không cần nằm trong nón nhìn: quái bám mắt theo người đang chạy, kể cả lúc
			-- đường vòng làm quái quay lưng hay người lách sang hông (trước đây mất dấu ngay chỗ đó)
			local tracking = monster.state == "Chase" and monster.target == p
			if distance <= range and (tracking or forward:Dot(toTarget.Unit) >= minDot)
				and lineOfSight(eye, target, character, exclude) then
				visible[p] = true
				if distance < bestDistance then
					best, bestDistance = p, distance
				end
				local found = true
				if delayed then
					local seenFor = (monster.sightTime[p] or 0) + m.SenseSeconds
					monster.sightTime[p] = seenFor
					found = distance < tuning(monster, "InstantRange") or seenFor >= seeSeconds(monster, p, root)
				end
				if found and distance < spottedDistance then
					spotted, spottedDistance = p, distance
				end
			end
		end
	end
	for p in monster.sightTime do
		if not visible[p] then
			monster.sightTime[p] = nil -- khuất giữa chừng: tính lại từ đầu
		end
	end
	monster.spotted = spotted
	if touched and not quiet and catchable(touched) and monster.state ~= "Catch" and os.clock() >= monster.alertUntil
		and not chasedByOther(monster, touched)
		and mayChase(monster, touched) then
		monster.spotted = touched
		if monster.state ~= "Chase" then
			startChase(monster, touched)
		end
		catch(monster, touched)
		return touched
	end
	-- Nghe người ở gần mà chưa thấy: quay về phía đó (tới xem), thời gian nhìn tính như bình thường
	if heard and not spotted and not quiet and (monster.state == "Patrol" or monster.state == "Suspicious") then
		local here = monster.root.Position
		local face = Vector3.new(heard.X, here.Y, heard.Z)
		if (face - here).Magnitude > 0.5 and forward:Dot((face - here).Unit) < minDot then
			monster.root.CFrame = CFrame.lookAt(here, face)
			monster.noisePos = heard
			monster.noiseSource = "footsteps"
		end
	end

	drawSenses(monster, if spotted then SEEN_COLOR elseif best then HEAR_COLOR else VISION_COLOR)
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
		monster.noiseSource = source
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
	-- Kích thước cho Pathfinding theo loại quái (Config.<Kind>.AgentRadius/AgentHeight), mặc định Config.Monster
	local own = (Config :: any)[kind]
	local agentRadius = if type(own) == "table" and own.AgentRadius then own.AgentRadius else m.AgentRadius
	local agentHeight = if type(own) == "table" and own.AgentHeight then own.AgentHeight else m.AgentHeight
	local patrolRadius = if type(own) == "table" and own.PatrolAgentRadius then own.PatrolAgentRadius else agentRadius
	local monster: Monster = {
		model = model,
		kind = kind,
		humanoid = humanoid,
		root = root,
		eyeHeight = math.max(top - 0.4 - root.Position.Y, 0),
		path = PathfindingService:CreatePath({
			AgentRadius = agentRadius,
			AgentHeight = agentHeight,
			AgentCanJump = false,
			WaypointSpacing = m.WaypointSpacing,
		}),
		jumpPath = PathfindingService:CreatePath({
			AgentRadius = agentRadius,
			AgentHeight = agentHeight,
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
		avoidPlayer = nil,
		avoidPos = nil,
		avoidUntil = 0,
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
		alertUntil = 0,
		lastSeenPlayer = nil,
		stunnedUntil = 0,
		breaching = false,
		held = false,
		lockedDoor = nil,
		lockedDoorAt = 0,
		suppressedAt = nil,
		sightTime = {},
		spotted = nil,
		safeWaitUntil = 0,
		stareUntil = 0,
		stareTarget = nil,
		stareCooldownUntil = 0,
		patrolPath = PathfindingService:CreatePath({
			AgentRadius = patrolRadius,
			AgentHeight = agentHeight,
			AgentCanJump = false,
			WaypointSpacing = m.WaypointSpacing,
		}),
		routeDwell = {},
		routeDir = 1,
		dwellUntil = 0,
		pauseUntil = 0,
		relentless = false,
		dwellIndex = 0,
		slot = nil,
		variant = nil,
		touchTime = {},
		giveUpUntil = {},
		noiseSource = nil,
		lureBox = nil,
		lureAt = 0,
		lureCount = 0,
		lureIgnoreUntil = 0,
		chaseAnchor = Vector3.zero,
		chaseBest = math.huge,
		chaseProgressAt = 0,
		pathFails = 0,
		moveAnchor = Vector3.zero,
		moveStuckTime = 0,
		rejoinTryAt = 0,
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
	local glowBrightness = tuning(monster, "GlowBrightness")
	if glowBrightness > 0 and root:FindFirstChild("MonsterGlow") == nil then
		for _, offset in m.GlowOffsets do
			local attachment = Instance.new("Attachment")
			attachment.Name = "MonsterGlow"
			attachment.Position = offset
			local light = Instance.new("PointLight")
			light.Brightness = glowBrightness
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
	local behavior = behaviors[kind]
	local z = zone or zoneNear(monster.root.Position)
	if z and not (behavior and behavior.roam) then
		assignRoute(monster, z, route) -- loại quái có roam riêng (Intruder) không đi tuyến PatrolZone
	elseif z then
		model:SetAttribute("Zone", z)
	end
	if mode == "Suppressed" then
		setSuppressed(monster, true) -- đang điểm danh: cất ngay, hết Suppressed thì quái hiện ra ở chỗ spawn
	end
	return model
end

-- Tạo quái ở điểm đầu của một tuyến chạy đêm nay trong khu `zone`. Khu có nhiều tuyến thì mỗi lần gọi
-- chọn tuyến đang ít quái nhất, nên gọi N lần là N con chia N tuyến (xem MonsterAI.RouteCount).

-- Điểm xuất hiện trên tuyến (GDD v1.0 6.1): cách mọi người chơi ít nhất SpawnMinPlayerDistance và khu an toàn
-- ít nhất SpawnMinSafeDistance, chọn ngẫu nhiên trong các điểm thoả; không có thì lấy điểm xa người chơi nhất.
local function spawnIndex(kind: string, route: Route): number
	local own = (Config :: any)[kind] or {}
	local minPlayer = own.SpawnMinPlayerDistance or 0
	local minSafe = own.SpawnMinSafeDistance or 0
	local ok, farthest, farthestDistance = {}, 1, -1
	for i, point in route.points do
		local nearest = math.huge
		for _, p in Players:GetPlayers() do
			local root = rootOf(p)
			if root then
				nearest = math.min(nearest, (root.Position - point).Magnitude)
			end
		end
		if nearest > farthestDistance then
			farthest, farthestDistance = i, nearest
		end
		if nearest >= minPlayer and safeDistance(point) >= minSafe then
			table.insert(ok, i)
		end
	end
	return if #ok > 0 then ok[math.random(#ok)] else farthest
end

-- Thả quái cho đêm (NightDirector gọi): vào chỗ (Slot) đang ít quái nhất của khu `zone`, xuất hiện ở một
-- điểm tuyến xa người chơi (spawnIndex), StartGraceSeconds đầu chỉ đi tuần, chưa phát hiện ai.
function MonsterAI.Spawn(kind: string, zone: number): Model?
	local route = pickRoute(zone, nil, kind)
	if route == nil or #route.points == 0 then
		warn(`[MonsterAI] Khu {zone} không có PatrolZone để đặt {kind}`)
		return nil
	end
	local index = spawnIndex(kind, route)
	local model = spawnAt(kind, CFrame.new(route.points[index] + Vector3.new(0, SPAWN_LIFT, 0)), zone, route)
	local monster = model and monsters[model]
	if monster then
		local grace = ((Config :: any)[kind] or {}).StartGraceSeconds or 0
		monster.quietUntil = math.max(monster.quietUntil, os.clock() + grace)
		monster.routeIndex = index
		monster.dwellIndex = index -- không đứng nhìn ngay ở chỗ vừa xuất hiện
	end
	return model
end

-- Số chỗ (Slot) của khu trong đêm nay: NightDirector thả mỗi chỗ một con. Điểm tuyến không có Slot thì
-- mỗi tuyến tính là một chỗ (cách cũ).
function MonsterAI.RouteCount(zone: number): number
	return #slotsOf(zone)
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
		or os.clock() < monster.stunnedUntil or os.clock() < monster.pauseUntil or monster.state == "Catch"
		or not catchable(p) or services.WorldService.IsSafe(root.Position) then
		return false
	end
	monster.quietUntil = 0
	startChase(monster, p)
	monster.lastSeenPos = root.Position -- chưa chắc thấy (bị chiếu đèn từ sau lưng): tới chỗ người đó trước
	monster.lastSeenAt = os.clock()
	monster.lunging = lunge == true
	monster.alertUntil = 0 -- bị gọi dí thẳng (vd Guard bị chiếu đèn lúc đang sững): đuổi luôn
	model:SetAttribute("AlertUntil", nil)
	return true
end

-- Người quái đang dí (nil: không dí)
function MonsterAI.TargetOf(model: Model): Player?
	local monster = monsters[model]
	return if monster and monster.state == "Chase" then monster.target else nil
end

-- (17/12) Dí không ngừng (chạy về nhà an toàn): bỏ giới hạn thời gian dí, không mất dấu, không đứng nhìn gần nhà
-- an toàn; người bị dí vào khu an toàn / gục thì thả ra ngay. Tự tắt khi hết lượt dí. Trả false nếu quái không đang dí
function MonsterAI.SetRelentless(model: Model, on: boolean): boolean
	local monster = monsters[model]
	if monster == nil or monster.state ~= "Chase" or monster.target == nil then
		return false
	end
	monster.relentless = on
	return true
end

-- Bỏ dí, về tuyến; bỏ qua người đó GiveUpIgnoreSeconds (Thành 17/12: lúc chạy về nhà an toàn mỗi người chỉ bị
-- một Guard dí). Trả false nếu quái không đang dí
function MonsterAI.GiveUp(model: Model, reason: string): boolean
	local monster = monsters[model]
	if monster == nil or monster.state ~= "Chase" or monster.target == nil then
		return false
	end
	giveUpChase(monster, monster.target, reason)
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

-- Chắn đường vật mỏng ngoài trời (xem đầu file)

local function blockerGroup()
	pcall(function()
		PhysicsService:RegisterCollisionGroup(BLOCKER_GROUP)
	end)
	for _, group in PhysicsService:GetRegisteredCollisionGroups() do
		PhysicsService:CollisionGroupSetCollidable(BLOCKER_GROUP, group.name, false)
	end
end

local function padded(length: number): number
	return if length + 1 > BLOCKER_SIZE then length + 2 else BLOCKER_SIZE
end

-- Part thuộc một cửa (tag Door): không chắn, cửa là lối đi
local function isDoorPart(part: BasePart): boolean
	local node: Instance? = part.Parent
	while node and node ~= workspace do
		if CollectionService:HasTag(node, "Door") then
			return true
		end
		node = node.Parent
	end
	return CollectionService:HasTag(part, "Door")
end

local function makeBlocker(name: string, cframe: CFrame, size: Vector3, parent: Instance): BasePart
	local blocker = Instance.new("Part")
	blocker.Name = name
	blocker.Anchored = true
	blocker.Size = size
	blocker.CFrame = cframe
	blocker.Transparency = 1
	blocker.CanCollide = true
	blocker.CanQuery = false
	blocker.CanTouch = false
	blocker.CastShadow = false
	blocker.CollisionGroup = BLOCKER_GROUP
	blocker.Parent = parent
	return blocker
end

-- Hộp bao theo trục thế giới của các part va chạm trong `inst`
local function worldBounds(inst: Instance): (Vector3?, Vector3?)
	local parts: { BasePart } = {}
	if inst:IsA("BasePart") then
		table.insert(parts, inst)
	end
	for _, d in inst:GetDescendants() do
		if d:IsA("BasePart") and d.CanCollide then
			table.insert(parts, d)
		end
	end
	local lo: Vector3?, hi: Vector3? = nil, nil
	for _, part in parts do
		local cf, size = part.CFrame, part.Size
		local half = Vector3.new(
			math.abs(cf.RightVector.X) * size.X + math.abs(cf.UpVector.X) * size.Y + math.abs(cf.LookVector.X) * size.Z,
			math.abs(cf.RightVector.Y) * size.X + math.abs(cf.UpVector.Y) * size.Y + math.abs(cf.LookVector.Y) * size.Z,
			math.abs(cf.RightVector.Z) * size.X + math.abs(cf.UpVector.Z) * size.Y + math.abs(cf.LookVector.Z) * size.Z
		) / 2
		local a, b = cf.Position - half, cf.Position + half
		lo = if lo then lo:Min(a) else a
		hi = if hi then hi:Max(b) else b
	end
	return lo, hi
end

-- Config.Monster.ExtraBlockers: { Path = "Khu1.…" } (tên nào trên đường trùng nhiều anh em thì đi hết các nhánh,
-- vd "Khu2.12_HoiTruong.Cot.ThanCot" chắn thân của mọi model Cot) hoặc { Center, Size }
local function addExtraBlockers(root: Instance, folder: Instance): number
	local margin = Config.Monster.ExtraBlockerMargin
	local minSide = Config.Monster.ExtraBlockerMin
	local count = 0
	for _, spec in Config.Monster.ExtraBlockers do
		if spec.Center and spec.Size then
			makeBlocker(spec.Name or "ChanRieng", CFrame.new(spec.Center), spec.Size, folder)
			count += 1
			continue
		end
		local segments = string.split(spec.Path or "", ".")
		local matches: { Instance } = { root }
		for _, segment in segments do
			local nextMatches: { Instance } = {}
			for _, parent in matches do
				for _, child in parent:GetChildren() do
					if child.Name == segment then
						table.insert(nextMatches, child)
					end
				end
			end
			matches = nextMatches
		end
		local found = 0
		for _, inst in matches do
			local lo, hi = worldBounds(inst)
			if lo and hi then
				local size = hi - lo
				size = Vector3.new(
					math.max(size.X + margin * 2, minSide),
					size.Y,
					math.max(size.Z + margin * 2, minSide)
				)
				makeBlocker(inst.Name, CFrame.new((lo + hi) / 2), size, folder)
				found += 1
			end
		end
		if found == 0 then
			warn(`[MonsterAI] Khối chắn riêng: không thấy {spec.Path} (Config.Monster.ExtraBlockers)`)
		end
		count += found
	end
	return count
end

local function buildPathBlockers()
	local root = workspace:FindFirstChild("CaTrucCuoi")
	if root == nil then
		return
	end
	blockerGroup()
	local old = workspace:FindFirstChild(BLOCKER_FOLDER)
	if old then
		old:Destroy()
	end
	local boxes: { BasePart } = {}
	for _, inst in CollectionService:GetTagged("Building") do
		if inst:IsA("BasePart") then
			table.insert(boxes, inst)
		end
	end
	local gameplay = root:FindFirstChild("Gameplay")
	local up = RaycastParams.new()
	up.FilterType = Enum.RaycastFilterType.Exclude
	up.RespectCanCollide = true
	local folder = Instance.new("Folder")
	folder.Name = BLOCKER_FOLDER
	local count = 0
	for i, part in root:GetDescendants() do
		if i % 2000 == 0 then
			task.wait()
		end
		if not part:IsA("BasePart") or not part.CanCollide or (gameplay and part:IsDescendantOf(gameplay)) then
			continue
		end
		local cf, size = part.CFrame, part.Size
		local ax = math.abs(cf.RightVector.X) * size.X + math.abs(cf.UpVector.X) * size.Y + math.abs(cf.LookVector.X) * size.Z
		local ay = math.abs(cf.RightVector.Y) * size.X + math.abs(cf.UpVector.Y) * size.Y + math.abs(cf.LookVector.Y) * size.Z
		local az = math.abs(cf.RightVector.Z) * size.X + math.abs(cf.UpVector.Z) * size.Y + math.abs(cf.LookVector.Z) * size.Z
		local pos = part.Position
		if math.min(ax, az) >= THIN_MAX or math.max(ax, az) >= SMALL_MAX_LENGTH or ax * az >= SMALL_MAX_AREA
			or ay < THIN_MIN_HEIGHT or pos.Y - ay / 2 > THIN_MAX_BOTTOM or isDoorPart(part) then
			continue
		end
		local indoor = false
		for _, box in boxes do
			local p = box.CFrame:PointToObjectSpace(pos)
			local half = box.Size / 2 + Vector3.new(BUILDING_MARGIN, BUILDING_MARGIN, BUILDING_MARGIN)
			if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then
				indoor = true
				break
			end
		end
		if indoor then
			continue
		end
		up.FilterDescendantsInstances = { part }
		if workspace:Raycast(pos + Vector3.new(0, ay / 2 + 0.1, 0), Vector3.new(0, OUTDOOR_PROBE, 0), up) then
			continue -- có mái phía trên: đồ dưới hiên, trong nhà
		end
		-- phủ cả hộp bao (cột đèn: cột ở một đầu, tay đèn ở đầu kia), nới thêm 1 stud mỗi bên
		makeBlocker(part.Name, CFrame.new(pos), Vector3.new(padded(ax), ay, padded(az)), folder)
		count += 1
	end
	-- Khối chắn riêng (Config.Monster.ExtraBlockers): vật trong nhà / dưới mái chạy thử thấy quái kẹt
	local extra = addExtraBlockers(root, folder)
	folder.Parent = workspace
	print(`[MonsterAI] Chắn đường {count} vật nhỏ ngoài trời + {extra} khối riêng cho Pathfinding`)
	-- nhóm va chạm đăng ký sau (service khác) mặc định va với nhóm chắn: tắt lại
	task.delay(10, blockerGroup)
end

-- Khối chắn ở cửa (Workspace/MonsterDoorBlockers), hai loại: cánh bản lề đang MỞ (xem openLeafBlocker) và
-- cửa đang khóa (attribute Locked = true): mỗi cánh đang ĐÓNG có một khối chắn vô hình cho Pathfinding
-- (Workspace/MonsterDoorBlockers). Cánh cửa mỏng và có PassThrough nên Pathfinding vẽ đường xuyên cửa khóa;
-- quái tới nơi không phá được, bỏ đích, tính đường mới lại qua đúng cửa đó (lặp mãi). Cánh đang mở (vd cửa
-- lùa toà 01 để mở sẵn, khoá lại chờ task Đóng khối) thì không chắn: lối đi vẫn thông.
local DOOR_BLOCKER_FOLDER = "MonsterDoorBlockers"
local doorBlockers: { [Instance]: { BasePart } } = {}
local watchedLeaves: { [Instance]: boolean } = {}

local function leavesOf(door: Instance): { PVInstance }
	local list: { PVInstance } = {}
	for _, node in door:GetDescendants() do
		if CollectionService:HasTag(node, "DoorLeaf") and node:IsA("PVInstance") then
			table.insert(list, node)
		end
	end
	return list
end

local function leafOpen(door: Instance, leaf: Instance?): boolean
	local open = if leaf then leaf:GetAttribute("Open") else nil
	if open == nil then
		-- DoorService chưa gắn trạng thái: cửa kéo theo TrangThai trong Studio, cửa bản lề theo DaMo
		return door:GetAttribute("TrangThai") == "Mo" or door:GetAttribute("DaMo") == true
	end
	return open == true
end

-- Cánh cửa bản lề đang MỞ: cánh chỉ dày ~0,3 stud nên Pathfinding không thấy, vẽ đường sát cánh rồi quái đâm
-- vào (chạy thử: kẹt lặp ở cửa bắc khối Đông tòa 01, phòng GV 2 tòa 07, CuaPhong tòa 12). Đặt một khối chắn phía
-- SAU cánh (giữa cánh và tường, chỗ không ai đi), mặt khối trùng mặt cánh: Pathfinding né cánh mà ô cửa không hẹp
-- lại. Phía nào là tường: dò hai bên bản lề dọc theo bề dày cánh, bên có tường (part va chạm, không thuộc cửa) là sau.
local OPEN_LEAF_DEPTH = 3 -- stud: bề dày khối chắn sau cánh (đủ dày để Pathfinding thấy)
local OPEN_LEAF_PROBE = 1.2 -- stud: điểm dò cách bản lề
local OPEN_LEAF_SETTLE = Config.Door.AnimSeconds + 0.1 -- giây: chờ cánh xoay xong mới đặt khối

local function openLeafBlocker(door: Instance, leaf: Instance, folder: Instance): BasePart?
	local hinge = leaf:FindFirstChild("BanLe", true)
	if hinge == nil or not hinge:IsA("Attachment") then
		return nil -- cửa kéo: cánh trượt vào sát tường, không chắn lối
	end
	-- Tấm lớn nhất của cánh: lấy hướng bề dày (pháp tuyến) và bề rộng
	local panel: BasePart? = if leaf:IsA("BasePart") then leaf else nil
	local best = if panel then panel.Size.X * panel.Size.Y * panel.Size.Z else 0
	for _, d in leaf:GetDescendants() do
		if d:IsA("BasePart") then
			local v = d.Size.X * d.Size.Y * d.Size.Z
			if v > best then
				panel, best = d, v
			end
		end
	end
	if panel == nil then
		return nil
	end
	local axes = {
		{ dir = panel.CFrame.RightVector, len = panel.Size.X },
		{ dir = panel.CFrame.UpVector, len = panel.Size.Y },
		{ dir = panel.CFrame.LookVector, len = panel.Size.Z },
	}
	local flat: { { dir: Vector3, len: number } } = {}
	local height = 0
	for _, a in axes do
		if math.abs(a.dir.Y) < 0.5 then
			table.insert(flat, { dir = Vector3.new(a.dir.X, 0, a.dir.Z).Unit, len = a.len })
		else
			height = a.len
		end
	end
	if #flat ~= 2 then
		return nil
	end
	table.sort(flat, function(a, b)
		return a.len < b.len
	end)
	local normal, thick = flat[1].dir, flat[1].len
	local along, width = flat[2].dir, flat[2].len

	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { door }
	for _, name in { BLOCKER_FOLDER, DOOR_BLOCKER_FOLDER } do
		local f = workspace:FindFirstChild(name)
		if f then
			table.insert(exclude, f)
		end
	end
	for _, m in monsters do
		table.insert(exclude, m.model)
	end
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = true
	local at = Vector3.new(hinge.WorldPosition.X, panel.Position.Y, hinge.WorldPosition.Z)
	local wallSide = 0
	for _, side in { 1, -1 } do
		local probe = at + normal * side * OPEN_LEAF_PROBE
		if #workspace:GetPartBoundsInBox(CFrame.new(probe), Vector3.new(0.6, 2, 0.6), params) > 0 then
			if wallSide ~= 0 then
				return nil -- hai bên đều có vật: không chắc, bỏ qua
			end
			wallSide = side
		end
	end
	if wallSide == 0 then
		return nil
	end
	local center = panel.Position + normal * wallSide * (thick / 2 + OPEN_LEAF_DEPTH / 2)
	return makeBlocker(door.Name .. "_CanhMo", CFrame.fromMatrix(center, along, Vector3.yAxis),
		Vector3.new(width + 0.4, height, OPEN_LEAF_DEPTH), folder)
end

local function refreshDoorBlockers(door: Instance)
	for _, blocker in doorBlockers[door] or {} do
		blocker:Destroy()
	end
	doorBlockers[door] = nil
	if door.Parent == nil or door:GetAttribute("LoaiCua") == "CuaSo" then
		return -- cửa sổ (Door có LoaiCua = "CuaSo") cao hơn sàn, không chắn đường đi của quái
	end
	local locked = door:GetAttribute("Locked") == true
	local nodes: { Instance } = leavesOf(door)
	if #nodes == 0 then
		if not locked then
			return
		end
		nodes = { door } -- chưa có cánh gắn tag: chắn cả cửa
	end
	local folder = workspace:FindFirstChild(DOOR_BLOCKER_FOLDER)
	if folder == nil then
		folder = Instance.new("Folder")
		folder.Name = DOOR_BLOCKER_FOLDER
		folder.Parent = workspace
	end
	local list: { BasePart } = {}
	for _, node in nodes do
		if leafOpen(door, if node == door then nil else node) then
			local blocker = if node ~= door then openLeafBlocker(door, node, folder) else nil
			if blocker then
				table.insert(list, blocker)
			end
			continue
		end
		if not locked then
			continue
		end
		local cframe: CFrame, size: Vector3
		if node:IsA("Model") then
			cframe, size = node:GetBoundingBox()
		elseif node:IsA("BasePart") then
			cframe, size = node.CFrame, node.Size
		else
			continue
		end
		table.insert(list, makeBlocker(door.Name, cframe,
			Vector3.new(math.max(size.X, BLOCKER_SIZE), size.Y, math.max(size.Z, BLOCKER_SIZE)), folder))
	end
	doorBlockers[door] = list
end

-- Cửa (Model tag Door) chứa `node`
local function doorOfNode(node: Instance): Instance?
	local current: Instance? = node.Parent
	while current and current ~= workspace do
		if CollectionService:HasTag(current, "Door") then
			return current
		end
		current = current.Parent
	end
	return nil
end

local function watchLeaf(leaf: Instance)
	if watchedLeaves[leaf] then
		return
	end
	watchedLeaves[leaf] = true
	leaf:GetAttributeChangedSignal("Open"):Connect(function()
		local door = doorOfNode(leaf)
		if door then
			refreshDoorBlockers(door) -- gỡ khối cũ ngay
			task.delay(OPEN_LEAF_SETTLE, function()
				if door.Parent then
					refreshDoorBlockers(door) -- cánh đã xoay xong
				end
			end)
		end
	end)
	local door = doorOfNode(leaf)
	if door then
		refreshDoorBlockers(door)
	end
end

local function watchDoor(door: Instance)
	refreshDoorBlockers(door)
	door:GetAttributeChangedSignal("Locked"):Connect(function()
		refreshDoorBlockers(door)
	end)
	door.Destroying:Connect(function()
		for _, blocker in doorBlockers[door] or {} do
			blocker:Destroy()
		end
		doorBlockers[door] = nil
	end)
end

function MonsterAI.Init(s: { [string]: any })
	services = s
end

function MonsterAI.Start()
	services.NoiseService.Heard:Connect(onHeard)
	services.HidingService.Changed:Connect(onHidden)
	services.KnockdownService.Revived:Connect(onRevived)
	services.DebugService.Register("monster", monsterCommand)
	task.spawn(buildPathBlockers)
	blockerGroup()
	for _, door in CollectionService:GetTagged("Door") do
		watchDoor(door)
	end
	CollectionService:GetInstanceAddedSignal("Door"):Connect(watchDoor)
	for _, leaf in CollectionService:GetTagged("DoorLeaf") do
		watchLeaf(leaf)
	end
	CollectionService:GetInstanceAddedSignal("DoorLeaf"):Connect(watchLeaf)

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
			if now < monster.alertUntil then
				-- Vừa phát hiện: đứng im quay mặt về người đó; hết sững thì stepSpeed tăng tốc từ 0
				monster.humanoid:Move(Vector3.zero)
				monster.speed = 0
				monster.humanoid.WalkSpeed = 0
				faceTarget(monster)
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
					monster.spotted = nil
					table.clear(monster.sightTime)
					if monster.suppressedAt == nil then
						drawSenses(monster, VISION_COLOR) -- đứng im (AI tắt, choáng, bị giữ) vẫn vẽ nón và vòng nghe
					end
					continue
				end
				monster.seen = look(monster)
				rejoinIfStuck(monster)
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
