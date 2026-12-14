--!strict
-- Services/Monsters/IntruderAI (cụm K5 Quái vật) · Roadmap D4
-- Hành vi riêng của Intruder (GDD v1.0 mục 5.2, 6.1, 6.3, 6.4), dựng trên khung chung MonsterAI. MonsterAI vẫn lo
-- mắt, tai (cảm nhận gần 360°), dí, bắt, mất dấu, phá cửa đóng, tìm đường và dịch chuyển khi kẹt (như Guard);
-- ở đây quyết định Intruder đi đâu (MonsterAI.SetBehavior):
--   - Chỉ vào tòa của đêm (Config.Intruder.BuildingsByNight, Đêm 1: 12, 01, 07, 16), tòa có IntruderPoint và
--     không phải khu an toàn. Khối Tây 01 (Khoi = "Tay") khoá trước Đêm 3.
--   - Xuất hiện sau FirstSpawnSeconds (90) kể từ lúc vào ca: tòa còn task chưa xong gần bảng giao việc nhất mà
--     không có người bên trong; vào ở một IntruderPoint tầng 1 không ai nhìn thấy, cách mọi người chơi và khu an
--     toàn ít nhất 60 stud. Không có thì chờ SpawnRetrySeconds (15) rồi thử lại.
--   - Ở đủ RoamSeconds (45) hoặc vừa bắt được người thì chọn tòa kế (khác tòa đang ở) theo ưu tiên:
--     1 tòa vừa có tiếng ồn task (NoiseMemory 30 giây) → 2 bù khoảng lặng: có người đang làm task của tòa đó
--     (Player.ActiveTask) ở trong tòa và đã QuietFillSeconds (30) không bị dí, không có quái trong
--     QuietNearMonster stud; mỗi lần bù cách nhau QuietFillCooldown (90) → 3 tòa có người → 4 tòa còn task →
--     5 ngẫu nhiên. Tòa vừa ở / vừa bắt người trong RevisitSeconds (150) xuống cuối ở mọi mức trừ mức 1.
--     Mỗi tòa tối đa 1 con; hai con không chung khu (hết tòa hợp lệ mới cho chung khu).
--   - Trong tòa: InRoomBias (60%) đi về phía phòng có người, còn lại lảng vảng giữa các IntruderPoint.
--   - Chỉ dí người ở trong tòa mình đang ở hoặc cách tòa không quá ChaseLeash (10) stud (Alarm/Siren thì
--     MonsterAI bỏ giới hạn). Thấy người trong SightRange (25) stud thì dí ngay.
--   - Vào tòa qua cửa (đi tới điểm hành lang tầng 1 gần nhất, MonsterAI tự mở cửa đóng) hoặc phá cửa sổ
--     IntruderPha: đứng ngoài, Breaching WindowBreakSeconds giây, kính vỡ, rồi trèo qua (Vaulting).
--     Ra khỏi tòa cũng vậy. Đêm 3 ưu tiên cửa sổ (Config.Intruder.WindowChance).
--   - Lảng vảng giữa các IntruderPoint của tòa trong RoamSeconds (45 / 60 / 60), dừng mỗi điểm PauseSeconds.
--     Hết giờ và không đang dí thì chọn tòa kế.
--   - Gõ cửa trước khi vào phòng: đang đi tới điểm Kieu = "Phong" mà gặp cửa đóng nằm giữa quái và điểm
--     thì Knocking rồi mới mở. Đang dí hoặc đang đi xem tiếng ồn thì không gõ.
--   - Tòa đang có Intruder: LightingService.SetRedLights(tòa, true) và NightState.IntruderBuildings = "07,12"
--     (client đọc để vẽ viền đỏ quanh tòa trong Config.Intruder.RedOutlineRange stud).
--   - Tuyến cố định (thay cho lảng vảng giữa IntruderPoint): đêm nào map có điểm tag IntruderRoute (Part, thuộc
--     tính Route, Order, Dem, Zone, Building, Dung tùy chọn) thì mỗi tuyến là "cách đi" trong tòa Building của nó,
--     và Intruder chỉ chọn trong các tòa có tuyến: xuất hiện ở một tòa có tuyến, ưu tiên tòa còn task (Thành chốt
--     30/11, thay cho "gần bảng giao việc, không có người" của GDD 6.1), tại điểm tuyến an toàn xa người nhất
--     (6.4); ở đủ RoamSeconds trong tòa
--     (tính từ lúc vào tòa) hoặc vừa bắt được người thì chọn tòa kế theo 5 mức ưu tiên (6.3), đi tới điểm gần
--     nhất của tuyến tòa đó. Trong tòa đi lần lượt theo Order rồi quay vòng, không trèo cửa sổ; dí xong về điểm
--     tuyến gần nhất. Không có điểm IntruderRoute thì chạy như cũ.
-- Chưa làm: chốt / chèn cửa (DoorService chưa có), đập cửa nhà ăn 21 (EventDirector), bỏ tòa đang có Event.
-- Lệnh debug: /debug intruder              -- liệt kê Intruder: tòa, việc đang làm, còn bao lâu
--             /debug intruder buildings    -- các tòa Intruder dùng được: khu, số điểm, số cửa sổ, mức ưu tiên
--             /debug intruder spawn [tòa]  -- thả 1 Intruder vào tòa (bỏ trống thì tự chọn)
--             /debug intruder go <tòa>     -- Intruder gần mình nhất sang tòa đó ngay
--             /debug intruder window       -- lần vào tòa kế của mọi Intruder đi cửa sổ
--             /debug intruder routes       -- các tuyến IntruderRoute của đêm nay
--             /debug intruder spawn <tuyến> -- thả 1 Intruder lên tuyến đó (bỏ trống: theo luật xuất hiện, không được thì
--                                          tuyến đầu tiên còn trống, bỏ qua luật an toàn)
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local KIND = "Intruder"
local POINT_TAG = "IntruderPoint"
local BUILDING_TAG = "Building"
local WINDOW_TAG = "Window"
local GROUND_PROBE = 12 -- stud: tìm sàn bên dưới trong khoảng này
local VAULT_ARC = 1.5 -- stud: trèo cửa sổ nhô lên giữa đường bấy nhiêu
local RECENT_POINTS = 2 -- không quay lại bấy nhiêu điểm vừa đứng
local ROUTE_TAG = "IntruderRoute"
local ROUTE_ARRIVE = 6 -- stud: đã dừng mà cách điểm tuyến trong bấy nhiêu (ngang) là tới (điểm ở chiếu nghỉ cầu thang Pathfinding không đặt chân đúng được)
local ROUTE_REJOIN = 25 -- stud: được gọi đi tiếp mà đang cách điểm tuyến xa hơn bấy nhiêu (vừa dí xong) thì về điểm gần nhất
local ARRIVE_HEIGHT = 6 -- stud: lệch độ cao tối đa khi tính là đã tới (HumanoidRootPart cao hơn sàn)
local LAND_SIZE = Vector3.new(3, 4.2, 3) -- chỗ đứng phá / chỗ đáp cửa sổ phải trống cỡ thân Intruder
local LAND_FLOOR_SLACK = 1.5 -- stud: chỗ đáp cao hơn sàn phòng quá bấy nhiêu là đang đáp lên bàn ghế

type Point = { pos: Vector3, kieu: string, tang: number, khoi: string? }
type Window = { part: BasePart, outside: Vector3, inside: Vector3, khoi: string? }
type Building = {
	id: string,
	zone: number,
	points: { Point },
	windows: { Window },
	cframe: CFrame,
	size: Vector3,
	center: Vector3,
}
type Route = {
	name: string,
	points: { Vector3 },
	dwell: { number }, -- giây đứng nhìn ở mỗi điểm (thuộc tính Dung)
	zone: number,
	building: Building?, -- tòa của tuyến (thuộc tính Building), cho mayChase và đèn đỏ
}
type Phase = "Travel" | "WindowIn" | "WindowOut" | "Roam"
-- Đổi tòa theo tuyến: đang đi ra khỏi tòa cũ, ra xong thì biến mất và hiện ở tuyến tòa đích
type Transfer = { route: Route, from: Building?, exit: Vector3?, startedAt: number, tries: number, seenSince: number? }
type Intruder = {
	model: Model,
	building: Building?, -- tòa đang ở hoặc đang đi tới
	nextBuilding: Building?, -- WindowOut: tòa đi tiếp sau khi trèo ra
	phase: Phase,
	goalPos: Vector3?, -- Travel / WindowIn / WindowOut: chỗ đang đi tới
	window: Window?, -- WindowIn / WindowOut: cửa sổ đang dùng
	target: Point?, -- Roam: điểm đang đi tới
	recent: { Point }, -- Roam: các điểm vừa đứng
	pauseUntil: number, -- Roam: đứng ở điểm tới mốc này; 0 = chưa tới điểm
	leaveAt: number, -- Roam: hết giờ ở tòa
	retries: number,
	busy: boolean, -- đang phá hoặc trèo cửa sổ
	forceWindow: boolean, -- /debug intruder window
	knocked: { [Instance]: number }, -- cửa → os.clock() lúc gõ
	route: Route?, -- đang đi tuyến cố định (IntruderRoute)
	routeIndex: number, -- điểm tuyến đang đi tới
	transfer: Transfer?, -- đang đổi tòa (ra khỏi tòa cũ, chờ biến mất)
}

local IntruderAI = {}

local services: { [string]: any } = {}
local catalog: { [string]: Building } = {}
local built = false
local intruders: { [Model]: Intruder } = {}
local recentNoise: { [string]: number } = {} -- tòa → os.clock() lúc có tiếng ồn task
local visitedAt: { [string]: number } = {} -- tòa → os.clock() lúc Intruder rời đi / bắt người ở đó
local lastDisturb: { [Player]: number } = {} -- người → os.clock() lần cuối bị dí hoặc có quái ở gần
local lastQuietFill = -math.huge -- os.clock() lần bù khoảng lặng gần nhất
local spawnGeneration = 0 -- mỗi lần SpawnForNight tăng lên: vòng chờ thả của đêm cũ tự dừng

-- Tiện ích

local function night(): number
	return services.NightDirector.Night()
end

local function byNight(list: { [number]: number }, fallback: number): number
	return list[night()] or fallback
end

local function rootOf(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function playerRoot(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- Mặt sàn bên dưới pos (bỏ qua người chơi và quái)
local function ground(pos: Vector3): Vector3?
	local exclude: { Instance } = {}
	for _, model in services.MonsterAI.All() do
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
	return if hit then hit.Position else nil
end

local function playSound(id: string, parent: Instance, range: number)
	if id == "" then
		return
	end
	local sound = Instance.new("Sound")
	sound.SoundId = id
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMaxDistance = range
	sound.Parent = parent
	sound:Play()
	Debris:AddItem(sound, 10)
end

-- Tòa

local function inside(b: Building, pos: Vector3): boolean
	local p = b.cframe:PointToObjectSpace(pos)
	return math.abs(p.X) <= b.size.X / 2 and math.abs(p.Y) <= b.size.Y / 2 and math.abs(p.Z) <= b.size.Z / 2
end

local function buildingAt(pos: Vector3): Building?
	for _, b in catalog do
		if inside(b, pos) then
			return b
		end
	end
	return nil
end

-- Khối Tây 01 khoá trước Đêm 3 (GDD 4.3.2)
local function allowed(b: Building, khoi: string?): boolean
	return not (b.id == "01" and khoi == "Tay" and night() < 3)
end

-- Tòa được vào trong đêm nay (Config.Intruder.BuildingsByNight; đêm không ghi thì mọi tòa)
local function openTonight(b: Building): boolean
	local list = Config.Intruder.BuildingsByNight[night()]
	return list == nil or table.find(list, b.id) ~= nil
end

local function allowedPoints(b: Building): { Point }
	local list = {}
	for _, point in b.points do
		if allowed(b, point.khoi) then
			table.insert(list, point)
		end
	end
	return list
end

local function nearestPoint(points: { Point }, pos: Vector3): Point?
	local best: Point? = nil
	local bestDistance = math.huge
	for _, point in points do
		local distance = (point.pos - pos).Magnitude
		if distance < bestDistance then
			best, bestDistance = point, distance
		end
	end
	return best
end

local landingSpot: (BasePart, Vector3, number) -> Vector3?

-- Chỗ đứng (mặt sàn `spot`) có trống cỡ thân Intruder không. Trả về part chắn (nếu có)
local function blockerAt(spot: Vector3, window: BasePart): BasePart?
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { window }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = true
	local parts = workspace:GetPartBoundsInBox(CFrame.new(spot + Vector3.new(0, LAND_SIZE.Y / 2 + 0.3, 0)), LAND_SIZE, params)
	return parts[1]
end

-- Chỗ đứng / chỗ đáp cạnh cửa sổ về phía `dir` (đơn vị, nằm ngang): thử xa dần khỏi kính và lệch sang hai bên,
-- lấy chỗ đầu tiên là sàn thấp nhất quanh đó (không phải mặt bàn, bậc nền) và trống cỡ thân Intruder.
local LAND_DEPTHS = { 0, 1, 2, 3, 4 } -- stud thêm vào WindowStandOff
local LAND_SIDES = { 0, 1.5, -1.5, 3, -3 }
landingSpot = function(window: BasePart, dir: Vector3, standOff: number): Vector3?
	local side = Vector3.new(-dir.Z, 0, dir.X)
	local floorY = math.huge
	local spots: { Vector3 } = {}
	for _, depth in LAND_DEPTHS do
		for _, lateral in LAND_SIDES do
			local spot = ground(window.Position + dir * (standOff + depth) + side * lateral)
			if spot then
				floorY = math.min(floorY, spot.Y)
				table.insert(spots, spot)
			end
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { window }
	params.RespectCanCollide = true
	local from = window.Position + dir * 0.75
	for _, spot in spots do
		-- sàn thấp nhất quanh đó, trống cỡ thân, nhìn thẳng từ ô cửa tới được (không sang phòng bên cạnh)
		local eye = spot + Vector3.new(0, 2.5, 0)
		if spot.Y - floorY <= LAND_FLOOR_SLACK and blockerAt(spot, window) == nil
			and workspace:Raycast(from, eye - from, params) == nil then
			return spot
		end
	end
	return nil
end

-- Pháp tuyến mặt kính: trục mỏng nhất của part cửa sổ
local function thinAxis(part: BasePart): Vector3
	local s = part.Size
	if s.X <= s.Y and s.X <= s.Z then
		return part.CFrame.RightVector
	elseif s.Z <= s.Y then
		return part.CFrame.LookVector
	end
	return part.CFrame.UpVector
end

local function buildCatalog()
	table.clear(catalog)
	local c = Config.Intruder
	local boxes: { [string]: BasePart } = {}
	for _, inst in CollectionService:GetTagged(BUILDING_TAG) do
		local id = inst:GetAttribute("BuildingId")
		if inst:IsA("BasePart") and id ~= nil then
			boxes[tostring(id)] = inst
		end
	end
	local grouped: { [string]: { Point } } = {}
	for _, inst in CollectionService:GetTagged(POINT_TAG) do
		local id = inst:GetAttribute("Building")
		if inst:IsA("BasePart") and id ~= nil then
			local kieu = inst:GetAttribute("Kieu")
			local tang = inst:GetAttribute("Tang")
			local khoi = inst:GetAttribute("Khoi")
			local key = tostring(id)
			grouped[key] = grouped[key] or {}
			table.insert(grouped[key], {
				pos = inst.Position,
				kieu = if typeof(kieu) == "string" then kieu else "HanhLang",
				tang = if typeof(tang) == "number" then tang else 1,
				khoi = if typeof(khoi) == "string" then khoi else nil,
			})
		end
	end
	for id, points in grouped do
		local box = boxes[id]
		local cframe: CFrame = CFrame.identity
		local size: Vector3 = Vector3.zero
		if box then
			cframe, size = box.CFrame, box.Size
		else
			-- Tòa chưa có khối tag Building (vd 10): lấy hộp bao các điểm, nới BuildingMargin
			local lo, hi = points[1].pos, points[1].pos
			for _, point in points do
				lo = lo:Min(point.pos)
				hi = hi:Max(point.pos)
			end
			local m = c.BuildingMargin
			lo -= Vector3.new(m, 2, m)
			hi += Vector3.new(m, 8, m)
			cframe, size = CFrame.new((lo + hi) / 2), hi - lo
			warn(`[IntruderAI] Tòa {id} chưa có khối tag Building, tạm dùng hộp bao các IntruderPoint`)
		end
		local center = cframe.Position
		if services.WorldService.IsSafe(center) then
			continue -- khu an toàn: Intruder không vào
		end
		local zoneAttribute = if box then box:GetAttribute("Zone") else nil
		local zone = if typeof(zoneAttribute) == "number" then zoneAttribute else services.WorldService.ZoneOf(center)
		catalog[id] = {
			id = id,
			zone = zone,
			points = points,
			windows = {},
			cframe = cframe,
			size = size,
			center = center,
		}
	end
	for _, inst in CollectionService:GetTagged(WINDOW_TAG) do
		local id = inst:GetAttribute("Building")
		local b = if id ~= nil then catalog[tostring(id)] else nil
		if b == nil or not inst:IsA("BasePart") or inst:GetAttribute("IntruderPha") ~= true then
			continue
		end
		local normal = thinAxis(inst)
		normal = Vector3.new(normal.X, 0, normal.Z)
		if normal.Magnitude < 0.01 then
			continue
		end
		normal = normal.Unit
		if flatDistance(inst.Position + normal, b.center) > flatDistance(inst.Position - normal, b.center) then
			normal = -normal -- normal hướng vào trong tòa
		end
		local outGround = landingSpot(inst, -normal, c.WindowStandOff)
		local inGround = landingSpot(inst, normal, c.WindowStandOff)
		if outGround == nil or inGround == nil then
			warn(`[IntruderAI] Cửa sổ {inst:GetFullName()}: không có chỗ trống để đứng phá{if outGround then "" else " (ngoài)"} / đáp{if inGround then "" else " (trong)"}, bỏ qua`)
			continue
		end
		local near = nearestPoint(b.points, inGround)
		table.insert(b.windows, {
			part = inst,
			outside = outGround,
			inside = inGround,
			khoi = if near then near.khoi else nil,
		})
	end
	local count = 0
	for _ in catalog do
		count += 1
	end
	print(`[IntruderAI] Nạp {count} tòa có IntruderPoint`)
end

local function ensureCatalog()
	if not built then
		built = true
		buildCatalog()
	end
end

-- Chọn tòa

local function playerInside(b: Building): boolean
	for _, p in Players:GetPlayers() do
		local state = services.PlayerState.Get(p)
		local root = playerRoot(p)
		if root and (state == "Alive" or state == "Hiding") and inside(b, root.Position) then
			return true
		end
	end
	return false
end

local function taskLeft(b: Building): boolean
	for _, t in services.TaskService.Active() do
		if not t.done and tostring(t.building) == b.id then
			return true
		end
	end
	return false
end

-- Có người đang làm task của tòa này ở trong tòa và đã yên QuietFillSeconds (GDD v1.0 6.3 "bù khoảng lặng")
local function quietInside(b: Building, now: number): boolean
	local c = Config.Intruder
	local taskBuilding: { [string]: string } = {}
	for _, t in services.TaskService.Active() do
		if not t.done then
			taskBuilding[t.taskId] = tostring(t.building)
		end
	end
	for _, p in Players:GetPlayers() do
		local active = p:GetAttribute("ActiveTask")
		local root = playerRoot(p)
		if typeof(active) == "string" and taskBuilding[active] == b.id and root and inside(b, root.Position)
			and services.PlayerState.Get(p) == "Alive" and now - (lastDisturb[p] or now) >= c.QuietFillSeconds then
			return true
		end
	end
	return false
end

-- Mức ưu tiên (GDD v1.0 6.3): 1 vừa có tiếng ồn task, 2 bù khoảng lặng, 3 có người, 4 còn task, 5 còn lại;
-- tòa vừa ở trong RevisitSeconds xuống mức 6 (trừ mức 1)
local function tierOf(b: Building, now: number): number
	local c = Config.Intruder
	local heard = recentNoise[b.id]
	if heard and now - heard <= c.NoiseMemory then
		return 1
	end
	local visited = visitedAt[b.id]
	if visited and now - visited < c.RevisitSeconds then
		return 6
	end
	if now - lastQuietFill >= c.QuietFillCooldown and quietInside(b, now) then
		return 2
	end
	if playerInside(b) then
		return 3
	end
	if taskLeft(b) then
		return 4
	end
	return 5
end
local TIERS = 6

-- Tòa kế cho `me` (nil khi spawn con mới): bỏ tòa đang ở, tòa con khác đang ở hoặc sắp tới, tòa hết điểm.
-- Ưu tiên tòa không chung khu với con khác; hết thì mới lấy tòa chung khu.
local function chooseBuilding(me: Intruder?, only: ((Building) -> boolean)?): Building?
	local now = os.clock()
	local taken: { [string]: boolean } = {}
	local otherZones: { [number]: boolean } = {}
	local function mark(b: Building?)
		if b then
			taken[b.id] = true
			otherZones[b.zone] = true
		end
	end
	for _, other in intruders do
		if other ~= me then
			mark(other.building)
			mark(other.nextBuilding)
		end
	end
	local strict: { { Building } } = {}
	local loose: { { Building } } = {}
	for tier = 1, TIERS do
		strict[tier], loose[tier] = {}, {}
	end
	for id, b in catalog do
		if taken[id] or (me ~= nil and me.building == b) or not openTonight(b) then
			continue
		end
		if (only and not only(b)) or (only == nil and #allowedPoints(b) == 0) then
			continue -- chế độ tuyến: chỉ tòa có tuyến; chế độ cũ: tòa phải có IntruderPoint
		end
		if Config.Intruder.OnePerZone then
			-- mỗi khu 1 con: đổi tòa chỉ trong khu mình; con mới chỉ vào khu chưa có con nào
			local myZone = if me and me.building then me.building.zone else nil
			if (myZone ~= nil and b.zone ~= myZone) or (myZone == nil and otherZones[b.zone]) then
				continue
			end
		end
		local tier = tierOf(b, now)
		table.insert(if otherZones[b.zone] then loose[tier] else strict[tier], b)
	end
	for pass, pool in { strict, loose } do
		for tier = 1, TIERS do
			local list = pool[tier]
			if #list == 0 then
				continue
			end
			if pass == 2 then
				warn("[IntruderAI] Không còn tòa khác khu, chọn tòa chung khu với Intruder khác")
			end
			if tier == 1 then
				table.sort(list, function(a, b)
					return (recentNoise[a.id] or 0) > (recentNoise[b.id] or 0)
				end)
				return list[1]
			elseif tier == 2 then
				lastQuietFill = now
				print(`[IntruderAI] Bù khoảng lặng: tới tòa {list[1].id}`)
			elseif tier == 6 then
				table.sort(list, function(a, b)
					return (visitedAt[a.id] or 0) < (visitedAt[b.id] or 0) -- tòa ở lâu nhất rồi trước
				end)
				return list[1]
			end
			return list[math.random(#list)]
		end
	end
	return nil
end

-- Đèn đỏ và viền đỏ

local function refreshRed()
	local ids = {}
	for _, it in intruders do
		local b = it.building
		if it.phase == "Roam" and b then
			table.insert(ids, b.id)
		end
	end
	table.sort(ids)
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	if nightState then
		nightState:SetAttribute("IntruderBuildings", table.concat(ids, ","))
	end
end

local function setRed(b: Building, on: boolean)
	services.LightingService.SetRedLights(b.id, on)
	refreshRed()
end

-- Đi giữa các tòa

local function entryPoint(b: Building, pos: Vector3): Point?
	local points = allowedPoints(b)
	local hall, groundFloor = {}, {}
	for _, point in points do
		if point.tang == 1 then
			table.insert(groundFloor, point)
			if point.kieu == "HanhLang" then
				table.insert(hall, point)
			end
		end
	end
	return nearestPoint(if #hall > 0 then hall elseif #groundFloor > 0 then groundFloor else points, pos)
end

local function nearestWindow(b: Building, pos: Vector3, side: "outside" | "inside"): Window?
	local best: Window? = nil
	local bestDistance = math.huge
	for _, w in b.windows do
		if allowed(b, w.khoi) then
			local spot = if side == "outside" then w.outside else w.inside
			local distance = (spot - pos).Magnitude
			if distance < bestDistance then
				best, bestDistance = w, distance
			end
		end
	end
	return best
end

local function beginRoam(it: Intruder, b: Building)
	it.building = b
	it.nextBuilding = nil
	it.phase = "Roam"
	it.goalPos = nil
	it.window = nil
	it.target = nil
	it.pauseUntil = 0
	it.retries = 0
	it.leaveAt = os.clock() + byNight(Config.Intruder.RoamSeconds, 60)
	setRed(b, true)
	print(`[IntruderAI] {it.model.Name} vào tòa {b.id} (khu {b.zone}), ở {byNight(Config.Intruder.RoamSeconds, 60)} giây`)
end

-- Đi tới tòa b: qua cửa (điểm hành lang tầng 1 gần nhất) hoặc tới chỗ đứng phá cửa sổ
local function startTravel(it: Intruder, b: Building, pos: Vector3)
	it.building = b
	it.nextBuilding = nil
	it.target = nil
	it.retries = 0
	local window = nearestWindow(b, pos, "outside")
	local useWindow = window ~= nil
		and (it.forceWindow or math.random() < byNight(Config.Intruder.WindowChance, 0))
	it.forceWindow = false
	if window and useWindow then
		it.phase = "WindowIn"
		it.window = window
		it.goalPos = window.outside
	else
		local entry = entryPoint(b, pos)
		it.phase = "Travel"
		it.window = nil
		it.goalPos = if entry then entry.pos else b.center
	end
	print(`[IntruderAI] {it.model.Name} đi tới tòa {b.id} bằng {if it.phase == "WindowIn" then "cửa sổ" else "cửa"}`)
end

-- Hết giờ ở tòa: chọn tòa kế, ra bằng cửa hoặc trèo cửa sổ
local function leave(it: Intruder, pos: Vector3)
	local old = it.building
	local nextBuilding = chooseBuilding(it)
	if nextBuilding == nil then
		it.leaveAt = os.clock() + 10 -- chưa có tòa nào đi được: ở thêm
		return
	end
	if old then
		it.phase = "Travel" -- rời tòa: refreshRed bỏ tòa cũ
		setRed(old, false)
		visitedAt[old.id] = os.clock()
	end
	local window = if old then nearestWindow(old, pos, "inside") else nil
	if window and math.random() < byNight(Config.Intruder.WindowChance, 0) then
		it.phase = "WindowOut"
		it.window = window
		it.nextBuilding = nextBuilding
		it.goalPos = window.inside
		it.target = nil
		it.retries = 0
		print(`[IntruderAI] {it.model.Name} rời tòa {if old then old.id else "?"} qua cửa sổ, sang {nextBuilding.id}`)
	else
		startTravel(it, nextBuilding, pos)
	end
end

-- Cửa sổ: phá rồi trèo

local function breakGlass(w: Window)
	local part = w.part
	part:SetAttribute("Vo", true)
	part.Transparency = 1
	part.CanCollide = false
	part.CanQuery = false
	playSound(Config.Intruder.GlassSoundId, part, Config.Intruder.WindowSoundRange)
end

local function vault(it: Intruder, root: BasePart, to: Vector3)
	local model = it.model
	local seconds = services.MonsterAnimation.Length(model, "Jump") or Config.Intruder.VaultSeconds
	local floor = ground(root.Position + Vector3.new(0, 1, 0))
	local lift = if floor then root.Position.Y - floor.Y else 3
	local from = root.Position
	local finish = to + Vector3.new(0, lift, 0)
	local flat = Vector3.new(finish.X - from.X, 0, finish.Z - from.Z)
	local rotation = if flat.Magnitude > 0.01 then CFrame.lookAt(Vector3.zero, flat).Rotation else root.CFrame.Rotation
	root.Anchored = true
	model:SetAttribute("Vaulting", true)
	local elapsed = 0
	while elapsed < seconds and model.Parent ~= nil do
		elapsed += task.wait()
		local alpha = math.min(elapsed / seconds, 1)
		local pos = from:Lerp(finish, alpha) + Vector3.new(0, math.sin(alpha * math.pi) * VAULT_ARC, 0)
		model:PivotTo(CFrame.new(pos) * rotation)
	end
	model:SetAttribute("Vaulting", nil)
	root.Anchored = false
	root.AssemblyLinearVelocity = Vector3.zero
	if model.Parent == workspace then
		pcall(function()
			root:SetNetworkOwner(nil)
		end)
	end
end

local function crossWindow(it: Intruder, outward: boolean)
	local model = it.model
	local root = rootOf(model)
	local w = it.window
	if root == nil or w == nil then
		return
	end
	it.busy = true
	services.MonsterAI.SetHeld(model, true)
	local glass = w.part.Position
	local here = root.Position
	root.CFrame = CFrame.lookAt(here, Vector3.new(glass.X, here.Y, glass.Z))
	if w.part:GetAttribute("Vo") ~= true then
		model:SetAttribute("Breaching", true)
		task.wait(Config.Intruder.WindowBreakSeconds)
		model:SetAttribute("Breaching", nil)
		if model.Parent == nil then
			return
		end
		breakGlass(w)
		print(`[IntruderAI] {model.Name} phá cửa sổ {w.part:GetFullName()}`)
	end
	vault(it, root, if outward then w.outside else w.inside)
	services.MonsterAI.SetHeld(model, false)
	it.busy = false
	if intruders[model] ~= it then
		return -- quái đã bị xoá trong lúc trèo
	end
	if outward then
		local nextBuilding = it.nextBuilding or chooseBuilding(it)
		if nextBuilding then
			startTravel(it, nextBuilding, root.Position)
		else
			it.building = nil
		end
	else
		beginRoam(it, it.building :: Building)
	end
end

-- Gõ cửa (MonsterAI gọi khi gặp cửa đóng trên đường)

local function knockSeconds(model: Model): number
	local length = services.MonsterAnimation.Length(model, "KnockDoor") or Config.Intruder.KnockSeconds
	return length * Config.Intruder.KnockLoops
end

local function beforeDoor(model: Model, door: Instance): number
	local it = intruders[model]
	local root = rootOf(model)
	if it == nil or root == nil or it.phase ~= "Roam" or model:GetAttribute("AIState") ~= "Patrol" then
		return 0 -- đang dí, đang đi xem tiếng ồn, hoặc đang đi giữa các tòa: mở luôn
	end
	local target = it.target
	if target == nil or target.kieu ~= "Phong" or not door:IsA("PVInstance") then
		return 0
	end
	local doorPos = door:GetPivot().Position
	if (doorPos - target.pos).Magnitude >= (root.Position - target.pos).Magnitude then
		return 0 -- cửa không nằm giữa quái và phòng (vd đang ra khỏi phòng)
	end
	local now = os.clock()
	local last = it.knocked[door]
	if last and now - last < Config.Intruder.KnockMemory then
		return 0
	end
	it.knocked[door] = now
	playSound(Config.Intruder.KnockSoundId, root, Config.Intruder.KnockSoundRange)
	return knockSeconds(model)
end

-- Quyết định đích (MonsterAI gọi khi quái rảnh)

-- Người (còn đứng, chưa trốn) ở trong tòa gần quái nhất
local function personInside(b: Building, from: Vector3): Vector3?
	local best: Vector3? = nil
	local bestDistance = math.huge
	for _, p in Players:GetPlayers() do
		local root = playerRoot(p)
		if root and services.PlayerState.Get(p) == "Alive" and inside(b, root.Position) then
			local distance = (root.Position - from).Magnitude
			if distance < bestDistance then
				best, bestDistance = root.Position, distance
			end
		end
	end
	return best
end

local function pickPoint(it: Intruder, b: Building): Point?
	local points = allowedPoints(b)
	-- InRoomBias: đi về phía phòng có người (điểm gần người đó nhất, cùng tầng), không biết chính xác chỗ
	local root = rootOf(it.model)
	local person = if root then personInside(b, root.Position) else nil
	if person and math.random() < Config.Intruder.InRoomBias then
		local best: Point? = nil
		local bestDistance = math.huge
		for _, point in points do
			local distance = flatDistance(point.pos, person) + math.abs(point.pos.Y - person.Y) * 3
			if point.kieu ~= "Phong" then
				distance += 6 -- ưu tiên điểm trong phòng
			end
			if distance < bestDistance and table.find(it.recent, point) == nil then
				best, bestDistance = point, distance
			end
		end
		if best then
			return best
		end
	end
	local fresh = {}
	for _, point in points do
		if table.find(it.recent, point) == nil then
			table.insert(fresh, point)
		end
	end
	local pool = if #fresh > 0 then fresh else points
	if #pool == 0 then
		return nil
	end
	return pool[math.random(#pool)]
end

-- Tuyến cố định (IntruderRoute)

local function runsTonight(inst: Instance): boolean
	local dem = inst:GetAttribute("Dem")
	if dem == nil then
		return true
	end
	for token in string.gmatch(tostring(dem), "[^,%s]+") do
		if tonumber(token) == night() then
			return true
		end
	end
	return false
end

-- Các tuyến của đêm nay (mỗi tuyến sắp theo Order), sắp theo tên
local function routesTonight(): { Route }
	ensureCatalog()
	local groups: { [string]: { BasePart } } = {}
	for _, inst in CollectionService:GetTagged(ROUTE_TAG) do
		if inst:IsA("BasePart") and inst:IsDescendantOf(workspace) and typeof(inst:GetAttribute("Order")) == "number"
			and runsTonight(inst) then
			local name = tostring(inst:GetAttribute("Route") or "IntruderRoute")
			groups[name] = groups[name] or {}
			table.insert(groups[name], inst)
		end
	end
	local list: { Route } = {}
	for name, parts in groups do
		table.sort(parts, function(a, b)
			return (a:GetAttribute("Order") :: number) < (b:GetAttribute("Order") :: number)
		end)
		local points, dwell = {}, {}
		for _, part in parts do
			table.insert(points, part.Position)
			local dung = part:GetAttribute("Dung")
			table.insert(dwell, if typeof(dung) == "number" then dung else 0)
		end
		local id = parts[1]:GetAttribute("Building")
		local building = if id ~= nil then catalog[tostring(id)] else nil
		if building == nil then
			building = buildingAt(points[1])
		end
		local zone = parts[1]:GetAttribute("Zone")
		table.insert(list, {
			name = name,
			points = points,
			dwell = dwell,
			zone = if typeof(zone) == "number" then zone elseif building then building.zone else 1,
			building = building,
		})
	end
	table.sort(list, function(a, b)
		return a.name < b.name
	end)
	return list
end

-- Tuyến của tòa b trong đêm nay (tòa có nhiều tuyến thì lấy ngẫu nhiên một)
local function routeOf(b: Building): Route?
	local list = {}
	for _, route in routesTonight() do
		if route.building == b then
			table.insert(list, route)
		end
	end
	return if #list > 0 then list[math.random(#list)] else nil
end

local function hasRoute(b: Building): boolean
	return routeOf(b) ~= nil
end

-- Điểm tuyến gần pos nhất (lệch tầng tính nặng hơn để không chọn điểm tầng trên ngay trên đầu)
local function nearestRouteIndex(route: Route, pos: Vector3): number
	local best, bestDistance = 1, math.huge
	for i, point in route.points do
		local distance = flatDistance(point, pos) + math.abs(point.Y - pos.Y) * 3
		if distance < bestDistance then
			best, bestDistance = i, distance
		end
	end
	return best
end

local function assignRoute(it: Intruder, route: Route, index: number)
	local old = it.building
	it.route = route
	it.routeIndex = index
	it.phase = "Roam"
	it.building = route.building
	it.nextBuilding = nil
	it.goalPos = nil
	it.window = nil
	it.target = nil
	it.pauseUntil = 0
	it.retries = 0
	it.leaveAt = math.huge -- đếm RoamSeconds từ lúc vào tòa (routeRoam)
	if old and old ~= route.building then
		services.LightingService.SetRedLights(old.id, false)
	end
	if route.building then
		setRed(route.building, true)
	else
		refreshRed()
	end
	print(`[IntruderAI] {it.model.Name} đi tuyến {route.name} ({#route.points} điểm), bắt đầu từ điểm {index}`)
end

-- Đi tuyến: tới điểm (đứng Dung giây nếu có) thì sang điểm kế, hết tuyến quay về điểm 1. MonsterAI chỉ hỏi
-- khi đang đứng yên: tới nơi, đi không tới, hoặc vừa dí xong.
-- Đổi tòa (tuyến cố định, Thành 02/12): đi ra khỏi tòa đang ở một đoạn (TransferExitStep stud ngoài hộp tòa, phía
-- gần nhất), lúc không người chơi nào nhìn thấy thì biến mất và hiện luôn ở một điểm IntruderRoute của tuyến tòa
-- đích (ưu tiên điểm khuất mắt, cách người chơi SpawnMinPlayerDistance; không có thì điểm xa người chơi nhất).
-- Đi ra mãi không được (quá MaxRetries lần hoặc TransferMaxSeconds giây) thì biến mất tại chỗ, vẫn phải khuất mắt.
local function exitSpot(b: Building, pos: Vector3): Vector3?
	local half = b.size / 2
	local p = b.cframe:PointToObjectSpace(pos)
	local step = Config.Intruder.TransferExitStep
	local alongX = half.X - math.abs(p.X) < half.Z - math.abs(p.Z) -- ra phía mặt X (gần hơn) hay mặt Z
	local exclude: { Instance } = {}
	for _, model in services.MonsterAI.All() do
		table.insert(exclude, model)
	end
	for _, pl in Players:GetPlayers() do
		if pl.Character then
			table.insert(exclude, pl.Character)
		end
	end
	for _, name in { "MonsterPathBlockers", "MonsterDoorBlockers" } do -- khối chắn vô hình cho Pathfinding
		local folder = workspace:FindFirstChild(name)
		if folder then
			table.insert(exclude, folder)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = exclude
	overlap.RespectCanCollide = true
	local body = Vector3.new(2, 5, 2)
	-- thử ngay trước mặt gần nhất, rồi dịch sang hai bên dọc mặt đó
	for _, slide in { 0, 6, -6, 12, -12 } do
		local out = if alongX
			then Vector3.new((if p.X >= 0 then 1 else -1) * (half.X + step), half.Y, p.Z + slide)
			else Vector3.new(p.X + slide, half.Y, (if p.Z >= 0 then 1 else -1) * (half.Z + step))
		local top = b.cframe:PointToWorldSpace(out)
		-- Mọi mặt chạm theo chiều dọc (mái hiên, sàn hành lang, bậc, đất...), rồi lấy mặt THẤP NHẤT có chỗ trống
		-- phía trên cho thân quái: lấy mặt chạm đầu tiên thì chỗ ra nằm trên mái; lấy mặt thấp nhất thì có khi là
		-- đất bị bó vỉa che kín, không đứng được
		local surfaces: { Vector3 } = {}
		local from = top + Vector3.new(0, 5, 0)
		local bottom = top.Y - b.size.Y - 40
		local seen = table.clone(exclude)
		for _ = 1, 10 do
			params.FilterDescendantsInstances = seen
			local hit = workspace:Raycast(from, Vector3.new(0, bottom - from.Y, 0), params)
			if hit == nil then
				break
			end
			table.insert(surfaces, hit.Position)
			if hit.Instance == workspace.Terrain then
				break
			end
			table.insert(seen, hit.Instance)
			from = hit.Position
		end
		for i = #surfaces, 1, -1 do
			local spot = surfaces[i]
			if #workspace:GetPartBoundsInBox(CFrame.new(spot + Vector3.new(0, 0.3 + body.Y / 2, 0)), body, overlap) == 0 then
				return spot
			end
		end
	end
	return nil
end

local routeSpawnIndex: (Route, boolean?) -> number? -- khai báo trước, gán ở phần Xuất hiện
local seenByPlayer: (Vector3, boolean?) -> boolean -- khai báo trước, gán ở phần Xuất hiện

local function startTransfer(it: Intruder, route: Route, pos: Vector3, now: number): Vector3?
	local from = it.building
	local exit = if from then exitSpot(from, pos) else nil
	it.transfer = { route = route, from = from, exit = exit, startedAt = now, tries = 0 }
	print(`[IntruderAI] {it.model.Name} rời tòa {if from then from.id else "?"}, ra ngoài rồi sang tòa {if route.building then route.building.id else "?"}`)
	return exit
end

-- Biến mất ở chỗ đang đứng rồi xuất hiện luôn ở một điểm của tuyến tòa đích (Thành 02/12): ưu tiên điểm an toàn
-- (khuất mắt, xa người chơi), không có thì điểm tuyến xa người chơi nhất. Có người đang nhìn thì chưa biến mất.
-- force: đổi tòa quá TransferForceSeconds thì biến mất bất chấp có người nhìn (trước đây đứng chờ mãi, 02/12)
local function finishTransfer(it: Intruder, pos: Vector3, now: number, force: boolean?): boolean
	local t = it.transfer :: Transfer
	if not force and seenByPlayer(pos, true) then
		t.seenSince = t.seenSince or now
		return false
	end
	local index = routeSpawnIndex(t.route, false) or routeSpawnIndex(t.route, true) or 1
	if t.from then
		visitedAt[t.from.id] = now
	end
	it.transfer = nil
	local spot = t.route.points[index]
	local root = rootOf(it.model)
	local rotation = if root then root.CFrame.Rotation else CFrame.identity
	it.model:PivotTo(CFrame.new(spot + Vector3.new(0, 4, 0)) * rotation)
	assignRoute(it, t.route, index)
	services.MonsterAI.MoveTo(it.model, spot) -- bỏ đích cũ (chỗ ra khỏi tòa cũ), đứng tại điểm vừa xuất hiện
	print(`[IntruderAI] {it.model.Name} biến mất ở {pos}, xuất hiện ở tuyến {t.route.name} điểm {index}`)
	return true
end

-- Ra khỏi hộp tòa cũ được bao nhiêu stud (âm: còn ở trong)
local function outsideBy(b: Building, pos: Vector3): number
	local p = b.cframe:PointToObjectSpace(pos)
	local half = b.size / 2
	return math.max(math.abs(p.X) - half.X, math.abs(p.Z) - half.Z)
end

-- roam chỉ được hỏi khi quái đứng yên (tới chỗ ra, hoặc không tìm được đường); watchTransfers kiểm tra thêm
-- mỗi TRANSFER_CHECK giây, vì quái đi lòng vòng gần chỗ ra (không tới hẳn) thì roam không được hỏi lại
local function transferStep(it: Intruder, pos: Vector3, now: number): Vector3?
	local c = Config.Intruder
	local t = it.transfer :: Transfer
	local from = t.from
	local out = from == nil or not inside(from, pos)
	local late = now - t.startedAt >= c.TransferMaxSeconds
	if not out and not late and t.exit then
		t.tries += 1
		if t.tries <= c.MaxRetries then
			return t.exit
		end
	end
	if finishTransfer(it, pos, now) then
		return nil
	end
	-- Có người đang nhìn: không đứng yên chờ (Thành 02/12), đi tiếp ra xa người gần nhất cho khuất mắt;
	-- đổi tòa quá TransferForceSeconds mà vẫn có người nhìn thì biến mất bất chấp
	if now - t.startedAt >= c.TransferForceSeconds then
		finishTransfer(it, pos, now, true)
		return nil
	end
	local nearest: Vector3? = nil
	local best = math.huge
	for _, p in Players:GetPlayers() do
		local root = playerRoot(p)
		if root and (root.Position - pos).Magnitude < best then
			nearest, best = root.Position, (root.Position - pos).Magnitude
		end
	end
	local away = if nearest then Vector3.new(pos.X - nearest.X, 0, pos.Z - nearest.Z) else Vector3.zero
	if away.Magnitude < 0.1 then
		local angle = math.random() * 2 * math.pi
		away = Vector3.new(math.cos(angle), 0, math.sin(angle))
	end
	return pos + away.Unit * c.TransferAwayStep
end

local TRANSFER_CHECK = 0.5
local function watchTransfers()
	while true do
		task.wait(TRANSFER_CHECK)
		local now = os.clock()
		local c = Config.Intruder
		for _, it in intruders do
			local t = it.transfer
			local root = rootOf(it.model)
			local state = it.model:GetAttribute("AIState")
			if t and root and not it.busy and state ~= "Chase" and state ~= "Catch" then
				local pos = root.Position
				local away = t.from == nil or outsideBy(t.from, pos) >= c.TransferExitStep / 2
				local force = now - t.startedAt >= c.TransferForceSeconds
				if away or force or now - t.startedAt >= c.TransferMaxSeconds then
					finishTransfer(it, pos, now, force)
				end
			end
		end
	end
end

local function routeRoam(it: Intruder, pos: Vector3): Vector3?
	local c = Config.Intruder
	local now = os.clock()
	if it.transfer then
		return transferStep(it, pos, now)
	end
	local here = it.building
	if it.leaveAt == math.huge and (here == nil or inside(here, pos)) then
		it.leaveAt = now + byNight(c.RoamSeconds, 60) -- vừa vào tòa
	end
	if now >= it.leaveAt then
		-- ở đủ giờ hoặc vừa bắt người: chọn tòa kế theo 5 mức ưu tiên, trong các tòa có tuyến (GDD v1.0 6.3)
		local nextBuilding = chooseBuilding(it, hasRoute)
		local nextRoute = if nextBuilding then routeOf(nextBuilding) else nil
		if nextRoute and here and nextRoute.building ~= here then
			local exit = startTransfer(it, nextRoute, pos, now)
			if exit then
				return exit
			end
			return transferStep(it, pos, now) -- không tìm được chỗ ra: biến mất tại chỗ khi khuất mắt
		elseif nextRoute then
			if here then
				visitedAt[here.id] = now
			end
			assignRoute(it, nextRoute, nearestRouteIndex(nextRoute, pos))
		else
			it.leaveAt = now + 10 -- chưa có tòa nào đi được: ở thêm
		end
	end
	local route = it.route :: Route
	local target = route.points[it.routeIndex]
	-- MonsterAI chỉ hỏi khi quái đứng yên, nên đứng trong ROUTE_ARRIVE là đã đi hết đường tới điểm này
	if flatDistance(pos, target) <= math.max(c.ArriveDistance, ROUTE_ARRIVE) and math.abs(pos.Y - target.Y) < ARRIVE_HEIGHT then
		local dwell = route.dwell[it.routeIndex] or 0
		if dwell > 0 then
			if it.pauseUntil == 0 then
				it.pauseUntil = now + dwell
			end
			if now < it.pauseUntil then
				return nil
			end
		end
		it.routeIndex = it.routeIndex % #route.points + 1
		it.pauseUntil = 0
		it.retries = 0
	elseif (target - pos).Magnitude > ROUTE_REJOIN and nearestRouteIndex(route, pos) ~= it.routeIndex then
		-- vừa dí xong (hoặc vừa đổi tuyến): về điểm tuyến gần nhất. Đang nhắm sẵn điểm gần nhất mà vẫn chưa tới
		-- thì xuống nhánh dưới đếm retries (trước đây xóa retries mỗi lần, đi không tới thì thử mãi một điểm)
		it.routeIndex = nearestRouteIndex(route, pos)
		it.pauseUntil = 0
		it.retries = 0
	else
		it.retries += 1
		if it.retries > c.MaxRetries then
			warn(`[IntruderAI] {it.model.Name} không tới được điểm {it.routeIndex} tuyến {route.name}, bỏ qua sang điểm kế`)
			it.routeIndex = it.routeIndex % #route.points + 1
			it.retries = 0
		end
	end
	return route.points[it.routeIndex]
end

local function track(model: Model): Intruder
	local it: Intruder = {
		model = model,
		building = nil,
		nextBuilding = nil,
		phase = "Travel",
		goalPos = nil,
		window = nil,
		target = nil,
		recent = {},
		pauseUntil = 0,
		leaveAt = 0,
		retries = 0,
		busy = false,
		forceWindow = false,
		knocked = {},
		route = nil,
		routeIndex = 1,
		transfer = nil,
	}
	intruders[model] = it
	model.Destroying:Connect(function()
		intruders[model] = nil
		local b = it.building
		if b and it.phase == "Roam" then
			setRed(b, false)
		end
	end)
	return it
end

-- Intruder tạo bằng /debug monster spawn Intruder: nhận về, ở trong tòa nào thì lảng vảng tòa đó
local function adopt(model: Model, root: BasePart): Intruder
	ensureCatalog()
	local it = track(model)
	if #routesTonight() > 0 then
		local here = buildingAt(root.Position)
		local b = if here and hasRoute(here) then here else chooseBuilding(it, hasRoute)
		local route = if b then routeOf(b) else nil
		if route then
			assignRoute(it, route, nearestRouteIndex(route, root.Position))
			return it
		end
	end
	local here = buildingAt(root.Position)
	if here and #allowedPoints(here) > 0 then
		beginRoam(it, here)
	else
		local b = chooseBuilding(it)
		if b then
			startTravel(it, b, root.Position)
		end
	end
	return it
end

local function roam(model: Model): Vector3?
	local root = rootOf(model)
	if root == nil then
		return nil
	end
	local it = intruders[model] or adopt(model, root)
	if it.busy then
		return nil
	end
	if it.route then
		return routeRoam(it, root.Position)
	end
	local c = Config.Intruder
	local now = os.clock()
	local pos = root.Position
	local b = it.building
	if b == nil then
		local chosen = chooseBuilding(it)
		if chosen == nil then
			return nil
		end
		startTravel(it, chosen, pos)
		return it.goalPos
	end

	if it.phase == "Roam" then
		if now >= it.leaveAt then
			leave(it, pos)
			return if it.phase == "Roam" then nil else it.goalPos
		end
		local target = it.target
		if target then
			if flatDistance(pos, target.pos) <= c.ArriveDistance and math.abs(pos.Y - target.pos.Y) < ARRIVE_HEIGHT then
				if it.pauseUntil == 0 then
					local lo, hi = c.PauseSeconds[1], c.PauseSeconds[2]
					it.pauseUntil = now + lo + math.random() * (hi - lo)
					table.insert(it.recent, 1, target)
					if #it.recent > RECENT_POINTS then
						table.remove(it.recent)
					end
				end
				if now < it.pauseUntil then
					return nil -- đứng ở điểm (MonsterAnimation phát Idle nếu có)
				end
			end
			-- tới rồi và đã dừng đủ, hoặc không tới được (kẹt, vừa dí xong): sang điểm khác
			it.target = nil
			it.pauseUntil = 0
		end
		local point = pickPoint(it, b)
		if point == nil then
			leave(it, pos)
			return if it.phase == "Roam" then nil else it.goalPos
		end
		it.target = point
		return point.pos
	end

	-- Travel / WindowIn / WindowOut
	local goal = it.goalPos
	if it.phase == "Travel" then
		if inside(b, pos) then
			beginRoam(it, b)
			return nil
		end
	elseif goal and flatDistance(pos, goal) <= c.ArriveDistance and math.abs(pos.Y - goal.Y) < ARRIVE_HEIGHT then
		task.spawn(crossWindow, it, it.phase == "WindowOut")
		return nil
	end
	it.retries += 1
	if it.retries > c.MaxRetries then
		warn(`[IntruderAI] {model.Name} không tới được {goal} ({it.phase}, tòa {b.id}), đổi cách`)
		if it.phase == "WindowIn" then
			local entry = entryPoint(b, pos) -- không tới được chỗ phá: đi cửa
			it.phase = "Travel"
			it.window = nil
			it.goalPos = if entry then entry.pos else b.center
			it.retries = 0
		elseif it.phase == "WindowOut" then
			local nextBuilding = it.nextBuilding
			if nextBuilding then
				startTravel(it, nextBuilding, pos) -- đi cửa ra (Pathfinding tự tìm lối)
			else
				it.building = nil
			end
		else
			local other = chooseBuilding(it) -- không tới được tòa này: chọn tòa khác
			if other then
				startTravel(it, other, pos)
			else
				it.retries = 0
			end
		end
	end
	return it.goalPos
end

-- Tiếng ồn task trong tòa: ưu tiên 1 khi chọn tòa
local function onHeard(pos: Vector3, _radius: number, source: string)
	if source ~= "task" and source ~= "debug" then
		return
	end
	ensureCatalog()
	local b = buildingAt(pos)
	if b then
		recentNoise[b.id] = os.clock()
	end
end

-- Thả quái

-- Có người chơi nào nhìn thấy điểm này không (tia từ đầu người chơi tới điểm không bị chắn)
-- activeOnly: bỏ qua người đang nằm bò / đã chết (vừa bị bắt thì nằm nhìn quái, không tính là "thấy")
seenByPlayer = function(pos: Vector3, activeOnly: boolean?): boolean
	local exclude: { Instance } = {}
	for _, model in services.MonsterAI.All() do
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
	local target = pos + Vector3.new(0, 2, 0)
	for _, p in Players:GetPlayers() do
		local head = p.Character and p.Character:FindFirstChild("Head")
		local state = if activeOnly then services.PlayerState.Get(p) else nil
		if activeOnly and (state == "Downed" or state == "Dead") then
			continue
		end
		if head and head:IsA("BasePart") then
			local offset = target - head.Position
			if workspace:Raycast(head.Position, offset, params) == nil then
				return true
			end
		end
	end
	return false
end

-- Khoảng cách tới khu an toàn gần nhất (tâm part SafeZone, trừ nửa cạnh lớn), math.huge nếu không có
local function safeDistance(pos: Vector3): number
	local best = math.huge
	for _, zone in CollectionService:GetTagged("SafeZone") do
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

-- Điểm xuất hiện an toàn trong tòa (GDD v1.0 6.1, 6.4): IntruderPoint tầng 1 không ai nhìn thấy, cách mọi người
-- chơi SpawnMinPlayerDistance và khu an toàn SpawnMinSafeDistance. Ưu tiên điểm hành lang.
local function safeSpawnPoint(b: Building): Point?
	local c = Config.Intruder
	local best: Point? = nil
	local bestScore = -math.huge
	for _, point in allowedPoints(b) do
		if point.tang ~= 1 then
			continue
		end
		local nearest = math.huge
		for _, p in Players:GetPlayers() do
			local root = playerRoot(p)
			if root then
				nearest = math.min(nearest, (root.Position - point.pos).Magnitude)
			end
		end
		if nearest < c.SpawnMinPlayerDistance or safeDistance(point.pos) < c.SpawnMinSafeDistance
			or seenByPlayer(point.pos) then
			continue
		end
		local score = nearest + (if point.kieu == "HanhLang" then 1000 else 0)
		if score > bestScore then
			best, bestScore = point, score
		end
	end
	return best
end

-- Tòa xuất hiện (GDD v1.0 6.1): tòa của đêm còn task chưa xong, không có người bên trong, gần bảng giao việc
-- (tag TaskBoard) nhất, có điểm xuất hiện an toàn
local function firstBuilding(): (Building?, Point?)
	local boards: { Vector3 } = {}
	for _, board in CollectionService:GetTagged("TaskBoard") do
		if board:IsA("BasePart") then
			table.insert(boards, board.Position)
		elseif board:IsA("Model") then
			table.insert(boards, board:GetPivot().Position)
		end
	end
	local taken: { [Building]: boolean } = {}
	for _, it in intruders do
		if it.building then
			taken[it.building] = true
		end
	end
	local list: { { b: Building, d: number } } = {}
	for _, b in catalog do
		if openTonight(b) and not taken[b] and taskLeft(b) and not playerInside(b) and #allowedPoints(b) > 0 then
			local d = math.huge
			for _, pos in boards do
				d = math.min(d, flatDistance(pos, b.center))
			end
			table.insert(list, { b = b, d = d })
		end
	end
	table.sort(list, function(x, y)
		return x.d < y.d
	end)
	for _, entry in list do
		local point = safeSpawnPoint(entry.b)
		if point then
			return entry.b, point
		end
	end
	return nil, nil
end

-- Thả 1 Intruder. b = nil: theo luật xuất hiện (firstBuilding); /debug intruder spawn <tòa> thì thả thẳng vào tòa
local function spawnIn(b: Building?): Model?
	ensureCatalog()
	local building, point = b, nil
	if building == nil then
		building, point = firstBuilding()
		if building == nil then
			return nil
		end
	else
		point = safeSpawnPoint(building) or entryPoint(building, building.center)
	end
	local pos = if point then point.pos else building.center
	local model = services.MonsterAI.SpawnAt(KIND, CFrame.new(pos + Vector3.new(0, 4, 0)), building.zone)
	if model == nil then
		return nil
	end
	beginRoam(track(model), building)
	return model
end

-- Điểm xuất hiện trên tuyến (GDD v1.0 6.4): xa người chơi nhất mà không ai nhìn thấy, cách người chơi và khu an
-- toàn đủ xa (như safeSpawnPoint). force = true (lệnh debug) thì bỏ qua luật an toàn.
routeSpawnIndex = function(chosen: Route, force: boolean?): number?
	local c = Config.Intruder
	local best, bestScore = nil :: number?, -math.huge
	for i, point in chosen.points do
		local nearest = math.huge
		for _, p in Players:GetPlayers() do
			local root = playerRoot(p)
			if root then
				nearest = math.min(nearest, (root.Position - point).Magnitude)
			end
		end
		local safe = nearest >= c.SpawnMinPlayerDistance and safeDistance(point) >= c.SpawnMinSafeDistance
			and not seenByPlayer(point)
		if (safe or force) and nearest > bestScore then
			best, bestScore = i, nearest
		end
	end
	return best
end

-- Tuyến xuất hiện: một trong các tòa có tuyến, chưa có Intruder khác (OnePerZone: khu chưa có Intruder khác);
-- tòa còn task chưa xong được ưu tiên
-- (cùng mức thì ngẫu nhiên). Điểm xuất hiện vẫn theo luật an toàn (routeSpawnIndex); tòa ưu tiên không có điểm
-- an toàn thì thử tòa kế
local function firstRoute(): (Route?, number?)
	local taken: { [Building]: boolean } = {}
	local takenZones: { [number]: boolean } = {}
	for _, it in intruders do
		if it.building then
			taken[it.building] = true
			takenZones[it.building.zone] = true
		end
		if it.nextBuilding then
			takenZones[it.nextBuilding.zone] = true
		end
	end
	local withTask, others = {}, {}
	for _, route in routesTonight() do
		local b = route.building
		if b and not taken[b] and not (Config.Intruder.OnePerZone and takenZones[b.zone]) then
			table.insert(if taskLeft(b) then withTask else others, route)
		end
	end
	for _, group in { withTask, others } do
		while #group > 0 do
			local route = table.remove(group, math.random(#group)) :: Route
			local index = routeSpawnIndex(route, false)
			if index then
				return route, index
			end
		end
	end
	return nil, nil
end

-- Thả 1 Intruder lên tuyến. route = nil: theo luật xuất hiện (firstRoute); có route (lệnh debug) thì force bỏ
-- qua luật an toàn
local function spawnOnRoute(route: Route?, force: boolean?): Model?
	local chosen, best = route, nil :: number?
	if chosen then
		best = routeSpawnIndex(chosen, force)
	else
		chosen, best = firstRoute()
	end
	if chosen == nil or best == nil then
		return nil
	end
	local model = services.MonsterAI.SpawnAt(KIND, CFrame.new(chosen.points[best] + Vector3.new(0, 4, 0)), chosen.zone)
	if model == nil then
		return nil
	end
	assignRoute(track(model), chosen, best)
	return model
end

local function nightRunning(): boolean
	local phase = services.NightDirector.Phase()
	return phase == "Night" or phase == "Gate"
end

-- NightDirector gọi lúc vào ca: Intruder xuất hiện sau FirstSpawnSeconds; chưa có chỗ thì thử lại mỗi
-- SpawnRetrySeconds. Trả về danh sách rỗng (quái thả sau, không chặn NightDirector).
function IntruderAI.SpawnForNight(n: number): { Model }
	local c = Config.Intruder
	spawnGeneration += 1
	local generation = spawnGeneration
	table.clear(visitedAt)
	table.clear(recentNoise)
	table.clear(lastDisturb)
	lastQuietFill = -math.huge
	local want = c.CountByNight[n] or 0
	print(`[IntruderAI] Đêm {n}: {want} Intruder sẽ xuất hiện sau {c.FirstSpawnSeconds} giây`)
	task.spawn(function()
		task.wait(c.FirstSpawnSeconds)
		local spawned = 0
		while spawned < want and generation == spawnGeneration and nightRunning() do
			local model = if #routesTonight() > 0 then spawnOnRoute(nil, false) else spawnIn(nil)
			if model then
				spawned += 1
			else
				print(`[IntruderAI] Chưa có tòa / điểm xuất hiện an toàn, thử lại sau {c.SpawnRetrySeconds} giây`)
				task.wait(c.SpawnRetrySeconds)
			end
		end
	end)
	return {}
end

-- Vừa bắt được người: tòa này tính là "vừa ở", hết đứng nhìn thì đổi tòa (GDD v1.0 6.3)
local function onCatch(model: Model, _p: Player, _pos: Vector3)
	local it = intruders[model]
	if it == nil then
		return
	end
	local b = it.building
	if b then
		visitedAt[b.id] = os.clock()
	end
	if it.route then
		it.leaveAt = 0 -- lần hỏi đường kế (đứng dậy xong) chọn tòa kế theo 5 mức ưu tiên (routeRoam)
		return
	end
	if it.phase == "Roam" then
		it.leaveAt = 0
		it.target = nil
	end
end

-- Chỉ dí người trong tòa mình đang ở, hoặc ra ngoài tòa không quá ChaseLeash stud (GDD v1.0 5.2)
local function mayChase(model: Model, p: Player): boolean
	local it = intruders[model]
	local root = rootOf(model)
	local target = playerRoot(p)
	if it == nil or root == nil or target == nil then
		return false
	end
	local b = buildingAt(root.Position) or (if it.phase == "Roam" then it.building else nil)
	if b == nil then
		return false
	end
	local leash = Config.Intruder.ChaseLeash
	local rel = b.cframe:PointToObjectSpace(target.Position)
	local half = b.size / 2 + Vector3.new(leash, leash, leash)
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

-- Theo dõi "lặng": người bị dí hoặc có quái trong QuietNearMonster stud thì tính lại từ đầu
local function trackQuiet()
	local c = Config.Intruder
	while true do
		task.wait(1)
		local now = os.clock()
		local monsterPositions: { Vector3 } = {}
		for _, model in services.MonsterAI.All() do
			local root = rootOf(model)
			if root then
				table.insert(monsterPositions, root.Position)
			end
		end
		for _, p in Players:GetPlayers() do
			local root = playerRoot(p)
			local chased = p:GetAttribute("ChasedBy")
			local disturbed = lastDisturb[p] == nil or (typeof(chased) == "string" and chased ~= "")
			if root and not disturbed then
				for _, pos in monsterPositions do
					if (pos - root.Position).Magnitude <= c.QuietNearMonster then
						disturbed = true
						break
					end
				end
			end
			if disturbed then
				lastDisturb[p] = now
			end
		end
	end
end

-- Lệnh debug

local function nearestIntruder(pos: Vector3): Intruder?
	local best: Intruder? = nil
	local bestDistance = math.huge
	for model, it in intruders do
		local root = rootOf(model)
		if root then
			local distance = (root.Position - pos).Magnitude
			if distance < bestDistance then
				best, bestDistance = it, distance
			end
		end
	end
	return best
end

local function intruderCommand(p: Player, action: string?, arg: string?)
	ensureCatalog()
	local now = os.clock()
	if action == "buildings" then
		local ids = {}
		for id in catalog do
			table.insert(ids, id)
		end
		table.sort(ids)
		print(`[IntruderAI] {#ids} tòa (ưu tiên: 1 ồn task, 2 bù khoảng lặng, 3 có người, 4 còn task, 5 còn lại, 6 vừa ở)`)
		for _, id in ids do
			local b = catalog[id]
			local open = if openTonight(b) then "" else " · đêm nay đóng"
			print(`[IntruderAI]   {id} · khu {b.zone} · {#allowedPoints(b)}/{#b.points} điểm · {#b.windows} cửa sổ · ưu tiên {tierOf(b, now)}{open}`)
		end
	elseif action == "routes" then
		local routes = routesTonight()
		print(`[IntruderAI] Đêm {night()}: {#routes} tuyến IntruderRoute{if #routes == 0 then " (đi theo tòa như cũ)" else ""}`)
		for _, route in routes do
			local users = 0
			for _, it in intruders do
				if it.route and it.route.name == route.name then
					users += 1
				end
			end
			print(`[IntruderAI]   {route.name} · khu {route.zone} · tòa {if route.building then route.building.id else "?"} · {#route.points} điểm · {users} con đang đi`)
		end
	elseif action == "spawn" and (arg == nil or catalog[arg] == nil) and #routesTonight() > 0 then
		local route: Route? = nil
		if arg then
			for _, r in routesTonight() do
				if r.name == arg then
					route = r
				end
			end
			if route == nil then
				error(`Không có tòa hay tuyến {arg} (xem /debug intruder routes)`)
			end
		end
		local model = spawnOnRoute(route, true)
		if model == nil and route == nil then
			-- không có tòa thoả luật xuất hiện: thả lên tuyến đầu tiên chưa có Intruder, bỏ qua luật an toàn
			for _, r in routesTonight() do
				local used = false
				for _, it in intruders do
					if (it.route and it.route.name == r.name) or (r.building and it.building == r.building) then
						used = true
					end
				end
				if not used then
					model = spawnOnRoute(r, true)
					break
				end
			end
		end
		print(`[IntruderAI] {if model then "Đã thả" else "Không thả được"} Intruder lên tuyến`)
	elseif action == "spawn" then
		local b = if arg then catalog[arg] else nil
		if arg and b == nil then
			error(`Không có tòa {arg} (xem /debug intruder buildings)`)
		end
		local model = spawnIn(b)
		print(`[IntruderAI] {if model then "Đã thả" else "Không thả được (chưa có tòa / điểm an toàn)"} Intruder`)
	elseif action == "go" then
		local b = if arg then catalog[arg] else nil
		local root = playerRoot(p)
		if b == nil or root == nil then
			error("Cần mã tòa có IntruderPoint, vd /debug intruder go 07")
		end
		local it = nearestIntruder(root.Position)
		if it == nil then
			error("Chưa có Intruder (dùng /debug intruder spawn)")
		end
		local itRoot = rootOf(it.model)
		if it.busy or itRoot == nil then
			error("Intruder đang phá hoặc trèo cửa sổ, thử lại sau")
		end
		local old = it.building
		if old and it.phase == "Roam" then
			it.phase = "Travel"
			setRed(old, false)
		end
		it.route = nil -- bỏ tuyến cố định, đi theo tòa
		startTravel(it, b, itRoot.Position)
		services.MonsterAI.MoveTo(it.model, it.goalPos :: Vector3)
	elseif action == "window" then
		for _, it in intruders do
			it.forceWindow = true
		end
		print("[IntruderAI] Lần vào tòa kế của mọi Intruder sẽ đi cửa sổ (nếu tòa có cửa sổ IntruderPha)")
	else
		local count = 0
		for model, it in intruders do
			count += 1
			local b, nb, target = it.building, it.nextBuilding, it.target
			local where = if b then b.id else "-"
			if nb then
				where ..= ` → {nb.id}`
			end
			local extra = ""
			if it.phase == "Roam" and it.leaveAt ~= math.huge then
				extra ..= ` · còn {math.max(0, math.ceil(it.leaveAt - now))}s`
			elseif it.phase == "Roam" then
				extra ..= " · đang tới tòa"

			end
			if target then
				extra ..= ` · tới {target.kieu} tầng {target.tang}`
			end
			local route = it.route
			if route then
				extra ..= ` · tuyến {route.name} điểm {it.routeIndex}/{#route.points}`
			end
			if it.busy then
				extra ..= " · đang qua cửa sổ"
			end
			print(`[IntruderAI]   {model.Name} · {it.phase} · tòa {where}{extra} · {model:GetAttribute("AIState")}`)
		end
		print(`[IntruderAI] {count} Intruder · đèn đỏ: {ReplicatedStorage.NightState:GetAttribute("IntruderBuildings") or ""}`)
	end
end

function IntruderAI.Init(s: { [string]: any })
	services = s
end

-- IntruderPoint là khối đỏ bán trong suốt để dễ đặt trong Studio: khi game chạy thì ẩn hẳn (không sửa map)
local function hidePoint(inst: Instance)
	if inst:IsA("BasePart") then
		inst.Transparency = 1
	end
end

function IntruderAI.Start()
	for _, inst in CollectionService:GetTagged(POINT_TAG) do
		hidePoint(inst)
	end
	CollectionService:GetInstanceAddedSignal(POINT_TAG):Connect(hidePoint)
	-- Catalog nạp lần đầu khi cần (thả quái, nghe ồn, lệnh debug): WorldService phải dựng khu xong trước
	services.MonsterAI.SetBehavior(KIND, {
		roam = roam,
		beforeDoor = beforeDoor,
		mayChase = mayChase,
		onCatch = onCatch,
		-- kẹt không về được tuyến: MonsterAI dịch chuyển về điểm tuyến tòa đang ở
		rejoinPoints = function(model: Model): { Vector3 }?
			local it = intruders[model]
			local route = it and it.route
			return if route then route.points else nil
		end,
	})
	task.spawn(trackQuiet)
	task.spawn(watchTransfers)
	services.NoiseService.Heard:Connect(onHeard)
	services.DebugService.Register("intruder", intruderCommand)
end

return IntruderAI