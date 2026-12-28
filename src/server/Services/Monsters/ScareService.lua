--!strict
-- Cảnh hù ngẫu nhiên (K5, Thành 02/12, bản thử). Config.Scare.
--   Mở cửa thường (Thành 28/12 bật lại, tắt khi Config.Scare.DoorScare = false): cửa vừa từ đóng sang mở, người
--        Alive gần cửa nhất trong DoorOpenerRange có DoorChanceFirst (chưa bị kiểu này trong đêm) / DoorChance bị hù:
--        quái đứng yên phía bên kia khung cửa DoorStandSeconds rồi biến mất, trừ DoorSanityLoss (0). Theo giới hạn
--        của hù thấy ma nhưng thời gian chờ riêng DoorCooldownSeconds (canDoor).
--        Tính cả cửa của task tự mở khi xong bước (bẻ khoá, mở bằng chìa, cạy cửa kho).
--        Không hù ở cửa sổ và cửa nhà an toàn (SafeZone).
--   Gương (tắt khi Config.Scare.MirrorScare = false): part tag ScareMirror hoặc tên "Guong". Hết StartGraceSeconds,
--        gài 1 gương ngẫu nhiên (mỗi lúc chỉ 1 gương): đèn phòng đó chớp tắt (LightingService.Flicker liên tục).
--        Ai nhìn vào gương gài liên tục MirrorLookSeconds là chắc chắn bị hù (bỏ qua cooldown và giới hạn đêm):
--        trong gương hiện mặt quái lao tới mặt kính; xong gương hết gài, đèn sáng lại, MirrorRearmSeconds sau gài
--        gương khác. Gương không gài: không hù.
--   Cửa hé (đang tắt từ 28/12, bật bằng Config.Scare.AjarScare): cả server mỗi lúc chỉ 1 cửa hé, cạnh 1 người chơi bất kì. Cánh hé được: cửa bản lề đang đóng cách
--        người đó AjarMinRange–AjarRange stud, trước mặt, nhìn thấy; không hé cửa đôi. Cả cụm cửa quanh người đó tính chung 1 lần gieo
--        (Thành 16/12): khi có cánh hé được chưa gieo trong AjarRetrySeconds, gieo 1 lần với tỉ lệ của người đó rồi
--        đánh dấu đã gieo mọi cánh trong AjarRange quanh họ; trúng thì hé 1 cánh ngẫu nhiên trong cụm AjarDegrees độ
--        (chỉ máy người đó thấy, Fx "Scare" "Ajar"; nhiều người trúng cùng lúc thì chọn ngẫu nhiên 1).
--        Tỉ lệ mỗi người: bắt đầu AjarChanceBase, mỗi lần gieo trượt cộng AjarChanceStep, tối đa AjarChanceMax; có cửa
--        hé cho người đó thì về lại AjarChanceBase. Người đó đi xa quá
--        AjarLeaveRange (hoặc không còn Alive, bị dí, cửa bị mở/khoá) thì cửa khép lại, cửa hé chuyển sang chỗ khác.
--        Người đó mở cửa ấy ra là luôn bị hù: quái lao vào mặt, trừ SanityLoss; hù xong AjarCooldownSeconds mới có
--        cửa hé tiếp.
--   (13/12) Tự gieo mỗi CheckSeconds:
--     Sột soạt (ngoài trời, đang đi trên cỏ hoặc gần bụi tag BuiCay): Fx "Scare" "Rustle" vị trí, "Snap"|"Pass".
--     Bước chân đi theo (trong toà, đang đi): Fx "Scare" "Follow".
--     Thở sau gáy (trong toà, một mình, không giữ E, sau lưng trống): Fx "Scare" "Breath" "Behind"|"Front"|"None".
--     Sột soạt, đi theo và thở kiểu None là tiếng động lừa: giới hạn riêng LightMaxPerNight / LightCooldownSeconds,
--     không trừ sanity. Thở Behind/Front tính như hù thấy ma (MaxPerNight, CooldownSeconds), trừ BreathSanityLoss,
--     không ra hai lần liền.
--   Chỉ người bị hù thấy (server gửi Fx "Scare", client Monsters/ScareFx dựng quái cục bộ), trừ SanityLoss.
--   Không hù khi: chưa vào đêm đủ StartGraceSeconds, không Alive, đang bị dí (ChasedBy) hoặc vừa hết bị dí chưa
--   quá QuietAfterChaseSeconds, quái thật trong QuietMonsterDistance, chưa hết CooldownSeconds, đã đủ MaxPerNight,
--   chưa cách lần hù bất kì trước đó MinGapSeconds, đang trong một cảnh hù khác hoặc có cửa hé chờ mở (busy, 17/12).
-- Lệnh debug: /debug scare door | mirror | ajar | arm [all|off] | here [stand] | rustle [snap|pass] |
--   breath [behind|front|none] | follow | info
--   door: cửa gần nhất; mirror: gương gần nhất; ajar: hé cửa gần nhất (mở ra là bị hù);
--   arm: gài gương gần nhất (all: gài mọi gương, off: gỡ hết); here [stand] (stand: kiểu mở cửa thường, đứng yên); here: quái hiện trước mặt (xem model). Bỏ qua tỉ lệ và cooldown.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local NightAreas = require(ReplicatedStorage.Shared.Defs.NightAreas)
local Net = require(ReplicatedStorage.Shared.Net)

local ScareService = {}

local MIRROR_TAG = "ScareMirror"
local MIRROR_NAME = "Guong"
local BUILDING_TAG = "Building"
local FOLIAGE_TAG = "BuiCay"
local TICK_SECONDS = 0.25

type PlayerTrack = {
	last: number, -- os.clock() lần hù gần nhất (lúc vào đêm tính như vừa hù, để có StartGraceSeconds)
	count: number, -- số lần đã bị hù trong đêm
	doorCount: number, -- số lần bị hù kiểu mở cửa thường trong đêm (lần đầu dùng DoorChanceFirst)
	doorLast: number, -- os.clock() lần hù mở cửa thường gần nhất (đếm riêng, không động tới last)
	ajarCount: number, -- số lần bị hù kiểu cửa hé trong đêm
	ajarChance: number, -- tỉ lệ hé cửa lần gieo tới (AjarChanceBase, tăng dần tới AjarChanceMax)
	lookMirror: BasePart?, -- gương đang nhìn
	lookTime: number,
	ajar: Ajar?, -- cửa đang hé cho người này (cả server chỉ 1 người có)
	ajarTried: { [Instance]: number }, -- cánh cửa → os.clock() lần gieo gần nhất
	lightLast: number, -- os.clock() lần tiếng động lừa gần nhất
	lightCount: number, -- số lần tiếng động lừa trong đêm
	sightLast: number, -- os.clock() lần hết cảnh chỉ thấy ma gần nhất (TrySight)
	sightCount: number, -- số cảnh chỉ thấy ma trong đêm
	scenePos: Vector3?, -- chỗ của cảnh đang chạy (TrySight, TryGhost), để người khác không gặp cảnh cùng chỗ
	lastChased: number, -- os.clock() lần cuối thấy đang bị dí
	lastKind: string?, -- kiểu hù thấy ma gần nhất
	lastAny: string?, -- kiểu gần nhất, tính cả tiếng động lừa và cảnh chỉ thấy ma (thở sau gáy không ra hai lần liền)
	busyUntil: number, -- os.clock(): cảnh hù đang diễn ra với người này tới lúc này (busyFor)
}
type Ajar = { door: Instance, leaf: Instance }

local services: { [string]: any } = {}
local tracks: { [Player]: PlayerTrack } = {}
local mirrors: { BasePart } = {}
local nightStarted: number? = nil
local nextArmAt: number? = nil -- os.clock() lúc được gài gương tiếp theo (nil: ngoài đêm)
local lastMirror: BasePart? = nil -- gương vừa hù, lần gài sau ưu tiên gương khác
local armed: { [BasePart]: Instance } = {} -- gương đang gài → đèn của phòng đó
local ajarOwner: Player? = nil -- người đang có cửa hé (cả server mỗi lúc chỉ 1)
local ajarNextAt: number? = nil -- os.clock() lúc được hé cửa tiếp (nil: ngoài đêm); hù xong + AjarCooldownSeconds
local FLICKER_PULSE = 0.6 -- giây: mỗi nhịp gia hạn chập chờn cho đèn phòng có gương gài
local LAMP_RADIUS = 1.5 -- stud: Flicker quanh tâm đèn, chỉ trúng đúng đèn đó

local function trackOf(p: Player): PlayerTrack
	local t = tracks[p]
	if t == nil then
		t = {
			last = 0,
			count = 0,
			doorCount = 0,
			doorLast = -math.huge,
			ajarCount = 0,
			ajarChance = Config.Scare.AjarChanceBase,
			lookMirror = nil,
			lookTime = 0,
			ajar = nil,
			ajarTried = {},
			lightLast = 0,
			lightCount = 0,
			sightLast = -math.huge,
			sightCount = 0,
			scenePos = nil,
			lastChased = -math.huge,
			lastKind = nil,
			lastAny = nil,
			busyUntil = 0,
		}
		tracks[p] = t
	end
	return t
end

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function headOf(p: Player): Vector3?
	local character = p.Character
	local head = character and character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head.Position
	end
	local root = rootOf(p)
	return if root then root.Position + Vector3.new(0, 1.5, 0) else nil
end

-- Mỗi lúc mỗi người chỉ 1 cảnh hù (Thành 17/12): đang có cảnh hù diễn ra (busyUntil), hoặc đang có cửa hé chờ
-- người đó mở, thì không gieo / không kích hoạt cảnh khác (cửa hé, gương gài, thở sau gáy, đi theo, sột soạt).
-- Thời gian một cảnh kéo dài, theo kiểu (khớp với client Monsters/ScareFx):
local function busyFor(kind: string, ...: any): number
	local c = Config.Scare
	local args = { ... }
	local variant = if table.find(args, "Front") then "Front" elseif table.find(args, "Stand") then "Stand" else nil
	if kind == "Breath" then
		-- tiếng thở to dần, chờ quay lại, (Front) chờ quay lên trước, rồi âm tắt dần / thì thầm
		return c.BreathRampSeconds + c.BreathWindowSeconds + (if variant == "Front" then c.BreathFrontWaitSeconds else 0)
			+ c.BreathSeenWaitSeconds + c.SoundSeconds
	elseif kind == "Follow" then
		return c.FollowMaxSeconds + c.FollowStopLag + 1
	elseif kind == "Rustle" then
		return c.RustleSnapPause + c.RustleRunSeconds + 1
	elseif kind == "Mirror" then
		return c.MirrorDarkSeconds + c.ShowSeconds + c.SoundSeconds
	elseif kind == "Door" then
		return if variant == "Stand" then c.DoorSeenWaitSeconds + c.DoorStandSeconds + c.LaughSeconds else c.GrabSeconds + c.SoundSeconds
	elseif kind == "Ajar" then
		return 4 -- cánh hé từ từ (ScareFx AJAR_SECONDS 3,5)
	end
	return c.ShowSeconds + c.SoundSeconds
end

local function markBusy(p: Player, kind: string, ...: any)
	local t = trackOf(p)
	t.busyUntil = math.max(t.busyUntil, os.clock() + busyFor(kind, ...))
end

-- Người này đang trong một cảnh hù (hoặc có cửa hé chờ mở)
local function busy(p: Player, now: number): boolean
	local t = trackOf(p)
	return now < t.busyUntil or t.ajar ~= nil
end

local function isChased(p: Player): boolean
	local chased = p:GetAttribute("ChasedBy")
	return type(chased) == "string" and chased ~= ""
end

-- Điều kiện chung của mọi kiểu hù: trong đêm, Alive, không bị dí và đã yên QuietAfterChaseSeconds, cách lần hù
-- bất kì trước đó MinGapSeconds, không có quái thật gần
local function quietFor(p: Player, now: number): boolean
	local c = Config.Scare
	if not c.Enabled or nightStarted == nil then
		return false
	end
	if p:GetAttribute("State") ~= "Alive" or isChased(p) then
		return false
	end
	local t = trackOf(p)
	if busy(p, now) then
		return false
	end
	if now - t.lastChased < c.QuietAfterChaseSeconds then
		return false
	end
	if now - math.max(t.last, t.doorLast, t.lightLast, t.sightLast) < c.MinGapSeconds then
		return false
	end
	local root = rootOf(p)
	if root == nil then
		return false
	end
	local monsterAI = services.MonsterAI
	if monsterAI and monsterAI.All then
		for _, model in monsterAI.All() do
			if model.Parent ~= nil and (model:GetPivot().Position - root.Position).Magnitude < c.QuietMonsterDistance then
				return false
			end
		end
	end
	return true
end

-- Có được hù thấy ma người này lúc này không (bỏ qua tỉ lệ)
local function canScare(p: Player, now: number): boolean
	local c = Config.Scare
	local t = trackOf(p)
	if t.count >= c.MaxPerNight or now - t.last < c.CooldownSeconds then
		return false
	end
	return quietFor(p, now)
end

-- Có được hù kiểu mở cửa thường không: như canScare nhưng chờ theo DoorCooldownSeconds, không theo CooldownSeconds
local function canDoor(p: Player, now: number): boolean
	local c = Config.Scare
	local t = trackOf(p)
	if t.count >= c.MaxPerNight or now - t.doorLast < c.DoorCooldownSeconds then
		return false
	end
	return quietFor(p, now)
end

-- Có được phát tiếng động lừa cho người này lúc này không
local function canLight(p: Player, now: number): boolean
	local c = Config.Scare
	local t = trackOf(p)
	if t.lightCount >= c.LightMaxPerNight or now - t.lightLast < c.LightCooldownSeconds then
		return false
	end
	return quietFor(p, now)
end

-- Gửi cảnh hù xuống client, tính cooldown và số lần; loss: sanity bị trừ (mặc định SanityLoss)
local function fireLoss(p: Player, loss: number, kind: string, ...: any)
	local t = trackOf(p)
	t.last = os.clock()
	t.count += 1
	t.lastKind = kind
	t.lastAny = kind
	markBusy(p, kind, ...)
	Net.FireClient("Fx", p, "Scare", kind, ...)
	local sanity = services.SanityService
	if sanity and loss > 0 then
		sanity.Change(p, -loss, "scare")
	end
end

local function fire(p: Player, kind: string, ...: any)
	fireLoss(p, Config.Scare.SanityLoss, kind, ...)
end

-- Tiếng động lừa: không trừ sanity, tính vào LightMaxPerNight
local function fireLight(p: Player, kind: string, ...: any)
	local t = trackOf(p)
	t.lightLast = os.clock()
	t.lightCount += 1
	t.lastAny = kind
	markBusy(p, kind, ...)
	Net.FireClient("Fx", p, "Scare", kind, ...)
end

-- Cửa ------------------------------------------------------------------------

local function rayParams(ignore: { Instance }): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return params
end

-- Chỗ quái đứng: phía bên kia khung cửa so với người chơi, chân trên sàn, mặt nhìn người chơi
local function doorSpot(door: Instance, p: Player): CFrame?
	local root = rootOf(p)
	if root == nil or not (door:IsA("Model") or door:IsA("BasePart")) then
		return nil
	end
	local center = if door:IsA("Model") then (door :: Model):GetBoundingBox().Position else (door :: BasePart).Position
	local flat = Vector3.new(center.X - root.Position.X, 0, center.Z - root.Position.Z)
	if flat.Magnitude < 0.1 then
		return nil
	end
	local dir = flat.Unit
	local spot = Vector3.new(center.X, root.Position.Y, center.Z) + dir * Config.Scare.DoorBehind
	local ignore: { Instance } = { door }
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(ignore, other.Character)
		end
	end
	local hit = workspace:Raycast(spot + Vector3.new(0, 4, 0), Vector3.new(0, -14, 0), rayParams(ignore))
	if hit == nil then
		return nil
	end
	local floor = hit.Position
	local look = Vector3.new(root.Position.X, floor.Y, root.Position.Z)
	return CFrame.lookAt(floor, look)
end

-- Đo tới khung bao của cửa, không phải tâm: cửa task có cửa cuốn cao, cửa kho rộng 25 stud, tâm cách người mở quá xa
local function nearestOpener(door: Instance): Player?
	local cf: CFrame, size: Vector3
	if door:IsA("Model") then
		cf, size = door:GetBoundingBox()
	elseif door:IsA("BasePart") then
		cf, size = door.CFrame, door.Size
	else
		return nil
	end
	local half = size / 2
	local best: Player? = nil
	local bestDist = Config.Scare.DoorOpenerRange
	for _, p in Players:GetPlayers() do
		local root = rootOf(p)
		if root then
			local rel = cf:PointToObjectSpace(root.Position)
			local d = (rel - rel:Max(-half):Min(half)).Magnitude
			if d < bestDist then
				best, bestDist = p, d
			end
		end
	end
	return best
end

-- lunge = true (cửa hé): quái lao tới, trừ sanity. false (mở cửa thường): quái chỉ đứng yên DoorStandSeconds
-- rồi biến mất, trừ DoorSanityLoss (0)
local function scareDoor(p: Player, door: Instance, lunge: boolean?): boolean
	local spot = doorSpot(door, p)
	if spot == nil then
		return false
	end
	if lunge then
		fire(p, "Door", spot)
	else
		-- đếm giờ riêng (doorLast): hù mở cửa không khoá cửa hé, thở sau gáy… trong CooldownSeconds
		local t = trackOf(p)
		local last = t.last
		fireLoss(p, Config.Scare.DoorSanityLoss, "Door", spot, "Stand")
		t.last = last
		t.doorLast = os.clock()
	end
	return true
end

-- Cửa sát khu an toàn (part tag SafeZone: nhà 33, 41, 42): không hé (Thành 17/12)
local function nearSafeZone(door: Instance): boolean
	local pos = if door:IsA("Model") then door:GetPivot().Position elseif door:IsA("BasePart") then door.Position else nil
	if pos == nil then
		return false
	end
	local margin = Config.Scare.AjarSafeZoneMargin or 0
	for _, zone in CollectionService:GetTagged("SafeZone") do
		if zone:IsA("BasePart") and zone:IsDescendantOf(workspace) then
			local p = zone.CFrame:PointToObjectSpace(pos)
			local half = zone.Size / 2 + Vector3.one * margin
			if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then
				return true
			end
		end
	end
	return false
end

-- Cửa đang mở (theo Changed): "Open" còn phát lại khi mở/đóng cánh thứ hai của cửa đôi, lúc đó không gieo hù
local openDoors: { [Instance]: boolean } = {}
-- Cửa đôi tách thành 2 Model (vd CuaChinh Hội trường) mở cùng lúc khi bẻ khoá xong: chỉ gieo 1 lần cho mỗi người
local DOOR_ROLL_GAP = 0.5
local lastDoorRoll: { [Player]: number } = {}

local function onDoorChanged(door: Instance, state: string)
	if state ~= "Open" then
		openDoors[door] = nil
		return
	end
	local justOpened = not openDoors[door]
	openDoors[door] = true
	local p = nearestOpener(door)
	if p == nil then
		return
	end
	local t = trackOf(p)
	local ajar = t.ajar
	if ajar and ajar.door == door then
		-- mở đúng cửa đang hé cho mình: luôn bị hù (chỉ cần còn Alive, không bị dí); hù xong AjarCooldownSeconds
		-- mới có cửa hé tiếp
		t.ajar = nil
		ajarOwner = nil
		local chased = p:GetAttribute("ChasedBy")
		if p:GetAttribute("State") == "Alive" and not (type(chased) == "string" and chased ~= "") then
			if scareDoor(p, door, true) then
				t.ajarCount += 1
				if ajarNextAt ~= nil then
					ajarNextAt = os.clock() + Config.Scare.AjarCooldownSeconds
				end
			end
		end
		return
	end
	-- mở cửa thường (Thành 28/12 bật lại): theo mọi giới hạn chung của hù thấy ma
	local c = Config.Scare
	if not c.DoorScare or not justOpened or not canDoor(p, os.clock()) then
		return
	end
	if door:GetAttribute("LoaiCua") == "CuaSo" or nearSafeZone(door) then
		return
	end
	local now = os.clock()
	if now - (lastDoorRoll[p] or -math.huge) < DOOR_ROLL_GAP then
		return
	end
	lastDoorRoll[p] = now
	local chance = if t.doorCount == 0 then c.DoorChanceFirst else c.DoorChance
	if math.random() < chance and scareDoor(p, door) then
		t.doorCount += 1
	end
end

-- Cửa hé ---------------------------------------------------------------------

local function hasHinge(leaf: Instance): boolean
	local hinge = leaf:FindFirstChild("BanLe", true)
	return hinge ~= nil and hinge:IsA("Attachment")
end

local function centerOf(inst: Instance): Vector3?
	if inst:IsA("BasePart") then
		return inst.Position
	elseif inst:IsA("Model") then
		return inst:GetBoundingBox().Position
	end
	return nil
end

-- Cánh hé được: cánh bản lề, cả cửa đang đóng, không khoá, không phải cửa sổ, quái không đang phá
-- Cửa đôi (Thành 16/12: không hé cửa đôi): Model cửa có từ 2 cánh trở lên, hoặc cửa 2 cánh tách thành 2 Model
-- cùng tên đứng sát nhau (vd CuaChinh Hội trường 12). Nhớ kết quả theo cửa.
local DOUBLE_TWIN_RANGE = 8 -- stud: Model cửa cùng tên trong khoảng này tính là cánh kia của cùng cửa đôi
local doubleDoor: { [Instance]: boolean } = {}

local function isDoubleDoor(door: Instance): boolean
	local cached = doubleDoor[door]
	if cached ~= nil then
		return cached
	end
	local leaves = 0
	for _, d in door:GetDescendants() do
		if CollectionService:HasTag(d, "DoorLeaf") then
			leaves += 1
		end
	end
	local double = leaves >= 2
	if not double then
		local here = centerOf(door)
		if here then
			for _, other in CollectionService:GetTagged("Door") do
				if other ~= door and other.Name == door.Name and other:IsDescendantOf(workspace) then
					local there = centerOf(other)
					if there and (there - here).Magnitude <= DOUBLE_TWIN_RANGE then
						double = true
						break
					end
				end
			end
		end
	end
	doubleDoor[door] = double
	return double
end

local function ajarable(leaf: Instance): Instance?
	if leaf:GetAttribute("Open") ~= false or not hasHinge(leaf) then
		return nil
	end
	local door = services.DoorService.DoorOf(leaf)
	if door == nil or door:GetAttribute("Open") == true or door:GetAttribute("Locked") == true or door:GetAttribute("LoaiCua") == "CuaSo" then
		return nil
	end
	if isDoubleDoor(door) then
		return nil -- không hé cửa đôi
	end
	if nearSafeZone(door) then
		return nil -- không hé cửa nhà an toàn
	end
	return door
end

local function setAjar(p: Player, door: Instance, leaf: Instance)
	if ajarOwner and ajarOwner ~= p then
		local old = trackOf(ajarOwner).ajar
		trackOf(ajarOwner).ajar = nil
		if old and old.leaf.Parent ~= nil and old.leaf:GetAttribute("Open") == false then
			Net.FireClient("Fx", ajarOwner, "Scare", "Ajar", old.leaf, false)
		end
	end
	trackOf(p).ajar = { door = door, leaf = leaf }
	ajarOwner = p
	markBusy(p, "Ajar")
	Net.FireClient("Fx", p, "Scare", "Ajar", leaf, true)
end

local function clearAjar(p: Player)
	local t = trackOf(p)
	local ajar = t.ajar
	if ajarOwner == p then
		ajarOwner = nil
	end
	if ajar == nil then
		return
	end
	t.ajar = nil
	if ajar.leaf.Parent ~= nil and ajar.leaf:GetAttribute("Open") == false then
		Net.FireClient("Fx", p, "Scare", "Ajar", ajar.leaf, false)
	end
end

-- Cửa hé của người đang giữ còn hợp lệ không: người còn trong game, Alive, không bị dí, chưa đi xa quá AjarLeaveRange,
-- cánh vẫn đóng
local function ajarHolds(p: Player, ajar: Ajar): boolean
	if p.Parent ~= Players or ajar.leaf.Parent == nil or ajar.leaf:GetAttribute("Open") ~= false then
		return false
	end
	local chased = p:GetAttribute("ChasedBy")
	if p:GetAttribute("State") ~= "Alive" or (type(chased) == "string" and chased ~= "") then
		return false
	end
	local head = headOf(p)
	local center = centerOf(ajar.leaf)
	return head ~= nil and center ~= nil and (center - head).Magnitude <= Config.Scare.AjarLeaveRange
end

local function stepAjar(now: number)
	local c = Config.Scare
	local owner = ajarOwner
	if owner then
		local ajar = trackOf(owner).ajar
		if ajar and ajarHolds(owner, ajar) then
			return
		end
		-- người đó đi xa (hoặc cửa không còn hé được): khép lại; cánh đó đã gieo nên AjarRetrySeconds sau mới gieo
		-- lại, cửa hé chuyển sang chỗ khác
		clearAjar(owner)
		ajarOwner = nil
		return
	end
	if not c.AjarScare or ajarNextAt == nil or now < ajarNextAt then
		return
	end
	-- Mỗi người: cụm cánh hé được quanh họ tính chung 1 lần gieo (Thành 16/12). Ai trúng thì vào danh sách,
	-- rồi chọn ngẫu nhiên 1 người: cả server mỗi lúc chỉ 1 cửa hé.
	local winners: { { p: Player, door: Instance, leaf: Instance } } = {}
	local leaves = CollectionService:GetTagged("DoorLeaf")
	for _, p in Players:GetPlayers() do
		if not canScare(p, now) then
			continue
		end
		local head = headOf(p)
		if head == nil then
			continue
		end
		local t = trackOf(p)
		local look = services.FlashlightService.Look(p)
		local ignore: { Instance } = {}
		if p.Character then
			table.insert(ignore, p.Character)
		end
		local cluster: { { door: Instance, leaf: Instance } } = {}
		local fresh = false -- trong cụm có cánh chưa gieo trong AjarRetrySeconds
		for _, leaf in leaves do
			local center = centerOf(leaf)
			if center == nil then
				continue
			end
			local offset = center - head
			local dist = offset.Magnitude
			if dist > c.AjarRange or dist < c.AjarMinRange or look:Dot(offset.Unit) < 0.5 then
				continue
			end
			local door = ajarable(leaf)
			if door == nil then
				continue
			end
			local hit = workspace:Raycast(head, offset + offset.Unit, rayParams(ignore))
			if hit == nil or not hit.Instance:IsDescendantOf(door) then
				continue
			end
			table.insert(cluster, { door = door, leaf = leaf })
			local tried = t.ajarTried[leaf]
			if tried == nil or now - tried >= c.AjarRetrySeconds then
				fresh = true
			end
		end
		if #cluster == 0 or not fresh then
			continue
		end
		-- gieo 1 lần cho cả cụm; đánh dấu đã gieo mọi cánh trong AjarRange quanh người đó (kể cả cánh sau lưng)
		for _, leaf in leaves do
			local center = centerOf(leaf)
			if center and (center - head).Magnitude <= c.AjarRange then
				t.ajarTried[leaf] = now
			end
		end
		if math.random() < t.ajarChance then
			local pick = cluster[math.random(#cluster)]
			table.insert(winners, { p = p, door = pick.door, leaf = pick.leaf })
		else
			t.ajarChance = math.min(t.ajarChance + c.AjarChanceStep, c.AjarChanceMax)
		end
	end
	if #winners == 0 then
		return
	end
	local pick = winners[math.random(#winners)]
	trackOf(pick.p).ajarChance = c.AjarChanceBase
	setAjar(pick.p, pick.door, pick.leaf)
end

-- Gương ----------------------------------------------------------------------

local function addMirror(inst: Instance)
	-- chỉ gương trong Workspace (bỏ bản sao lưu trong ServerStorage/_SaoLuu)
	if inst:IsA("BasePart") and inst:IsDescendantOf(workspace) and not table.find(mirrors, inst) then
		table.insert(mirrors, inst)
	end
end

-- Pháp tuyến mặt gương quay về phía điểm `from` (trục mỏng nhất của part)
local function mirrorNormal(mirror: BasePart, from: Vector3): Vector3
	local size = mirror.Size
	local cf = mirror.CFrame
	local axis = if size.X <= size.Y and size.X <= size.Z then cf.RightVector elseif size.Y <= size.Z then cf.UpVector else cf.LookVector
	return if (from - mirror.Position):Dot(axis) >= 0 then axis else -axis
end

local function looksAt(p: Player, mirror: BasePart, head: Vector3): boolean
	local c = Config.Scare
	local offset = mirror.Position - head
	if offset.Magnitude > c.MirrorRange or offset.Magnitude < 0.5 then
		return false
	end
	-- đứng trước mặt gương, không phải sau lưng tấm kính
	if mirrorNormal(mirror, head):Dot(-offset.Unit) < 0.2 then
		return false
	end
	local look = services.FlashlightService.Look(p)
	if look:Dot(offset.Unit) < math.cos(math.rad(c.MirrorLookAngle)) then
		return false
	end
	local ignore: { Instance } = {}
	if p.Character then
		table.insert(ignore, p.Character)
	end
	local params = rayParams(ignore)
	params.RespectCanCollide = false
	-- nhìn thấy tâm gương, hoặc phần trên gương (Thành 17/12: gương WC khu 3 sát bồn rửa, khối va chạm của bồn cao
	-- tới 2/3 gương nên tia tới tâm chạm bồn)
	local cf, size = mirror.CFrame, mirror.Size / 2
	local halfUp = math.abs(cf.RightVector.Y) * size.X + math.abs(cf.UpVector.Y) * size.Y + math.abs(cf.LookVector.Y) * size.Z
	for _, k in { 0, 0.5, 0.85 } do
		local target = mirror.Position + Vector3.new(0, halfUp * k, 0)
		local ray = target - head
		local hit = workspace:Raycast(head, ray + ray.Unit * 0.5, params)
		if hit ~= nil and (hit.Instance == mirror or hit.Instance:IsDescendantOf(mirror)) then
			return true
		end
	end
	return false
end

-- Mặt soi của gương quay về phía nào (phía tia chạm được mặt kính): pháp tuyến hướng ra phòng
local function openNormal(mirror: BasePart): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {}
	local base = mirrorNormal(mirror, mirror.Position + Vector3.new(1, 0, 0))
	for _, sign in { 1, -1 } do
		local from = mirror.Position + base * sign * 3
		local hit = workspace:Raycast(from, mirror.Position - from, params)
		if hit and hit.Instance == mirror then
			return base * sign
		end
	end
	return base
end

local function lampPosition(lamp: Instance): Vector3?
	if lamp:IsA("Model") then
		return lamp:GetPivot().Position
	elseif lamp:IsA("BasePart") then
		return lamp.Position
	end
	return nil
end

-- Điểm này có nằm trong vùng vào được của đêm nay không (Defs/NightAreas; đêm không ghi vùng thì mở cả map)
local function openTonight(pos: Vector3): boolean
	local area = NightAreas[services.NightDirector.Night()]
	local rects = area and area.Rects or {}
	local polygons = area and area.Polygons or {}
	if #rects == 0 and #polygons == 0 then
		return true
	end
	for _, r in rects do
		if pos.X >= r.x and pos.X <= r.x + r.w and pos.Z >= r.z and pos.Z <= r.z + r.h then
			return true
		end
	end
	for _, polygon in polygons do
		-- đếm số cạnh mà tia đi về phía +X cắt qua: lẻ là ở trong
		local inside = false
		local j = #polygon
		for i = 1, #polygon do
			local a, b = polygon[i], polygon[j]
			if (a[2] > pos.Z) ~= (b[2] > pos.Z) and pos.X < (b[1] - a[1]) * (pos.Z - a[2]) / (b[2] - a[2]) + a[1] then
				inside = not inside
			end
			j = i
		end
		if inside then
			return true
		end
	end
	return false
end

-- Đèn của phòng có gương: đèn tag PowerGrid/FlickerLight (có Light bên trong) gần nhất ở phía mặt soi. Phòng không có
-- đèn riêng (WC dãy 25, 28) thì lấy đèn gần nhất ở phía bên kia, là đèn hành lang ngoài cửa
local function lampOf(mirror: BasePart): Instance?
	local out = openNormal(mirror)
	local best: Instance? = nil
	local bestDist = Config.Scare.MirrorLampRange
	local other: Instance? = nil
	local otherDist = bestDist
	local seen: { [Instance]: boolean } = {}
	for _, tag in { "PowerGrid", "FlickerLight" } do
		for _, lamp in CollectionService:GetTagged(tag) do
			if seen[lamp] or not lamp:IsDescendantOf(workspace) or lamp:FindFirstChildWhichIsA("Light", true) == nil then
				continue
			end
			seen[lamp] = true
			local pos = lampPosition(lamp)
			if pos then
				local d = (pos - mirror.Position).Magnitude
				if (pos - mirror.Position):Dot(out) > 0 then
					if d < bestDist then
						best, bestDist = lamp, d
					end
				elseif d < otherDist then
					other, otherDist = lamp, d
				end
			end
		end
	end
	return best or other
end

local function armMirror(mirror: BasePart): boolean
	local lamp = lampOf(mirror)
	if lamp == nil then
		warn(`[ScareService] Gương {mirror:GetFullName()} không có đèn phòng trong {Config.Scare.MirrorLampRange} stud: không gài`)
		return false
	end
	armed[mirror] = lamp
	return true
end

-- Gài 1 gương ngẫu nhiên trong vùng vào được của đêm (ưu tiên khác gương vừa hù; gương không có đèn thì thử gương khác)
local function armRandom()
	local pool: { BasePart } = {}
	for _, mirror in mirrors do
		if mirror.Parent ~= nil and mirror ~= lastMirror and openTonight(mirror.Position) then
			table.insert(pool, mirror)
		end
	end
	if #pool == 0 and lastMirror and lastMirror.Parent ~= nil and openTonight(lastMirror.Position) then
		table.insert(pool, lastMirror)
	end
	while #pool > 0 do
		local mirror = table.remove(pool, math.random(#pool)) :: BasePart
		if armMirror(mirror) then
			print(`[ScareService] Gài gương {mirror:GetFullName()}`)
			return
		end
	end
end

-- (Thành 17/12) Hù gương: cửa (Model tag Door có KhoaKhiHuGuong = true) cùng phòng với gương, cách tối đa
-- MirrorDoorRange stud, tự đóng và khoá suốt cảnh hù rồi mở khoá lại (cánh vẫn đóng). Cùng phòng: tia từ mặt gương
-- tới tâm cửa (Attribute TamCua, không có thì tâm hộp bao) không vướng tường (chạm chính cửa hoặc không chạm gì)
local mirrorLocked: { [Instance]: boolean } = {}

local function lockMirrorDoors(mirror: BasePart)
	local c = Config.Scare
	local range = c.MirrorDoorRange or 0
	if range <= 0 then
		return
	end
	local characters = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(characters, p.Character)
		end
	end
	local params = rayParams(characters)
	local from = mirror.Position + openNormal(mirror) * 0.5
	local seconds = busyFor("Mirror")
	for _, door in CollectionService:GetTagged("Door") do
		if door:GetAttribute("KhoaKhiHuGuong") ~= true or not door:IsA("Model") or not door:IsDescendantOf(workspace)
			or door:GetAttribute("Locked") == true then
			continue
		end
		-- TamCua: tâm cánh lúc đóng (cửa đang mở thì hộp bao lệch theo cánh, tia đo sai phòng)
		local tam = door:GetAttribute("TamCua")
		local center = if typeof(tam) == "Vector3" then tam else (door :: Model):GetBoundingBox().Position
		if (center - mirror.Position).Magnitude > range then
			continue
		end
		-- Cửa có ObjectValue "GuongKhoa" (trỏ tới gương) thì chỉ khoá theo đúng gương đó (gương gắn sau vách che, tia
		-- tới cửa bị vách chắn dù cùng phòng); không có thì đo bằng tia
		local linked, listed = false, false
		for _, child in door:GetChildren() do
			if child.Name == "GuongKhoa" and child:IsA("ObjectValue") then
				listed = true
				linked = linked or child.Value == mirror
			end
		end
		if listed then
			if not linked then
				continue
			end
		else
			local hit = workspace:Raycast(from, center - from, params)
			if hit and not hit.Instance:IsDescendantOf(door) then
				continue -- khác phòng
			end
		end
		services.DoorService.Close(door)
		door:SetAttribute("Locked", true)
		mirrorLocked[door] = true
		print(`[ScareService] Hù gương: đóng và khoá {door:GetFullName()} {seconds} giây`)
		task.delay(seconds, function()
			if mirrorLocked[door] then
				mirrorLocked[door] = nil
				door:SetAttribute("Locked", false)
			end
		end)
	end
end

-- Gương gài vừa hù xong: hết gài, MirrorRearmSeconds sau mới gài gương tiếp
local function mirrorFired(mirror: BasePart)
	armed[mirror] = nil
	lastMirror = mirror
	if nextArmAt ~= nil then
		nextArmAt = os.clock() + Config.Scare.MirrorRearmSeconds
	end
end

-- Đèn phòng có gương gài: gia hạn chập chờn liên tục; gỡ gài thì hết nhịp là đèn sáng lại
local function pulseLamps()
	local lighting = services.LightingService
	if lighting == nil then
		return
	end
	for _, lamp in armed do
		local pos = lampPosition(lamp)
		if pos then
			lighting.Flicker(pos, LAMP_RADIUS, FLICKER_PULSE)
		end
	end
end

local function stepMirrors(dt: number, _now: number)
	local c = Config.Scare
	if not c.MirrorScare then
		return
	end
	for _, p in Players:GetPlayers() do
		local t = trackOf(p)
		local head = headOf(p)
		local seen: BasePart? = nil
		if head then
			for mirror in armed do
				if mirror.Parent ~= nil and looksAt(p, mirror, head) then
					seen = mirror
					break
				end
			end
		end
		if seen == nil then
			t.lookMirror, t.lookTime = nil, 0
			continue
		end
		local mirror = seen :: BasePart
		if t.lookMirror ~= mirror then
			t.lookMirror, t.lookTime = mirror, 0
		end
		t.lookTime += dt
		if t.lookTime < c.MirrorLookSeconds then
			continue
		end
		-- gương gài: chắc chắn hù (chỉ cần còn Alive, không bị dí, không đang trong cảnh hù khác: phải nhìn lại từ đầu)
		local chased = p:GetAttribute("ChasedBy")
		if p:GetAttribute("State") ~= "Alive" or (type(chased) == "string" and chased ~= "") then
			continue
		end
		if busy(p, _now) then
			t.lookMirror, t.lookTime = nil, 0
			continue
		end
		local lamp = armed[mirror]
		mirrorFired(mirror) -- hết gài: đèn thôi chớp (client tắt hẳn đèn trong lúc hù rồi trả về bình thường)
		t.lookMirror, t.lookTime = nil, 0
		lockMirrorDoors(mirror)
		fire(p, "Mirror", mirror, lamp)
	end
end

-- Sột soạt, đi theo, thở sau gáy (13/12) --------------------------------------

local buildings: { BasePart } = {}
local foliage: { Instance } = {}
local foliageFoot: { [Instance]: Vector3 } = {} -- gốc cây (đáy khung bao + 1 stud): tâm cây cao nằm giữa tán lá
local nextCheckAt = 0

local function addBuilding(inst: Instance)
	if inst:IsA("BasePart") and not table.find(buildings, inst) then
		table.insert(buildings, inst)
	end
end

local function addFoliage(inst: Instance)
	if (inst:IsA("BasePart") or inst:IsA("Model")) and not table.find(foliage, inst) then
		local cf, size
		if inst:IsA("Model") then
			cf, size = inst:GetBoundingBox()
		else
			cf, size = (inst :: BasePart).CFrame, (inst :: BasePart).Size
		end
		table.insert(foliage, inst)
		foliageFoot[inst] = cf.Position - Vector3.new(0, size.Y / 2 - 1, 0)
	end
end

local function insideBuilding(pos: Vector3): boolean
	for _, part in buildings do
		if part.Parent ~= nil then
			local rel = part.CFrame:PointToObjectSpace(pos)
			local half = part.Size / 2
			if math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z then
				return true
			end
		end
	end
	return false
end

local function charactersIgnore(): { Instance }
	local ignore: { Instance } = {}
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(ignore, other.Character)
		end
	end
	return ignore
end

local function flatLook(p: Player): Vector3?
	local look = services.FlashlightService and services.FlashlightService.Look(p)
	if typeof(look) ~= "Vector3" then
		local root = rootOf(p)
		look = root and root.CFrame.LookVector
	end
	if typeof(look) ~= "Vector3" then
		return nil
	end
	local flat = Vector3.new(look.X, 0, look.Z)
	return if flat.Magnitude > 1e-3 then flat.Unit else nil
end

local function alone(p: Player, pos: Vector3): boolean
	for _, other in Players:GetPlayers() do
		if other ~= p and other:GetAttribute("State") == "Alive" then
			local root = rootOf(other)
			if root and (root.Position - pos).Magnitude < Config.Scare.AloneRange then
				return false
			end
		end
	end
	return true
end

local function speedOf(root: BasePart): number
	local v = root.AssemblyLinearVelocity
	return Vector3.new(v.X, 0, v.Z).Magnitude
end

local function onGrass(p: Player): boolean
	local character = p.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil then
		return false
	end
	return table.find(Config.Scare.RustleMaterials, humanoid.FloorMaterial.Name) ~= nil
end

-- Chỗ phát tiếng sột soạt: bụi cây tag BuiCay cách RustleMinRange–RustleMaxRange, không ở trước mặt; không có
-- thì (đang đứng trên cỏ) một điểm trên mặt đất phía sau chếch sang bên
local function rustleSpot(p: Player, root: BasePart): Vector3?
	local c = Config.Scare
	local look = flatLook(p) or Vector3.new(0, 0, -1)
	local pool: { Vector3 } = {}
	for _, bush in foliage do
		local center = foliageFoot[bush]
		if center == nil or bush.Parent == nil then
			continue
		end
		local offset = center - root.Position
		local flat = Vector3.new(offset.X, 0, offset.Z)
		local d = flat.Magnitude
		if d >= c.RustleMinRange and d <= c.RustleMaxRange and look:Dot(flat.Unit) < 0.3 then
			table.insert(pool, center)
		end
	end
	if #pool > 0 then
		return pool[math.random(#pool)]
	end
	if not onGrass(p) then
		return nil
	end
	local angle = math.rad(math.random(-70, 70))
	local back = CFrame.fromAxisAngle(Vector3.yAxis, angle):VectorToWorldSpace(-look)
	local dist = c.RustleMinRange + math.random() * (c.RustleMaxRange - c.RustleMinRange)
	local guess = root.Position + back * dist
	local hit = workspace:Raycast(guess + Vector3.new(0, 8, 0), Vector3.new(0, -20, 0), rayParams(charactersIgnore()))
	return if hit then hit.Position + Vector3.new(0, 1, 0) else nil
end

local function nearFoliage(root: BasePart): boolean
	for _, bush in foliage do
		local foot = foliageFoot[bush]
		if foot and bush.Parent ~= nil then
			local flat = Vector3.new(foot.X - root.Position.X, 0, foot.Z - root.Position.Z)
			if flat.Magnitude <= Config.Scare.RustleMaxRange then
				return true
			end
		end
	end
	return false
end

-- Sau lưng (và trước mặt nếu front) có trống BreathClearance stud không, để ma hiện không lọt vào tường
local function breathRoom(p: Player, front: boolean): boolean
	local head = headOf(p)
	local look = flatLook(p)
	if head == nil or look == nil then
		return false
	end
	local params = rayParams(charactersIgnore())
	local reach = Config.Scare.BreathClearance
	if workspace:Raycast(head, -look * reach, params) then
		return false
	end
	if front and workspace:Raycast(head, look * reach, params) then
		return false
	end
	return true
end

local function rollBreath(): string
	local c = Config.Scare
	local r = math.random()
	if r < c.BreathBehindChance then
		return "Behind"
	elseif r < c.BreathBehindChance + c.BreathFrontChance then
		return "Front"
	end
	return "None"
end

-- Thử hù thở sau gáy; force: bỏ qua tỉ lệ, giới hạn (debug)
local function tryBreath(p: Player, now: number, variant: string, force: boolean?): boolean
	local t = trackOf(p)
	-- không ra hai lần liền (kể cả kiểu None), không ra trong nhà an toàn
	if not force and (t.lastAny == "Breath" or t.lastKind == "Breath" or p:GetAttribute("InSafeZone") == true) then
		return false
	end
	if variant == "None" then
		if not (force or canLight(p, now)) or not breathRoom(p, false) then
			return false
		end
		fireLight(p, "Breath", "None")
		return true
	end
	if not force and not canScare(p, now) then
		return false
	end
	if not breathRoom(p, variant == "Front") then
		return false
	end
	fireLoss(p, Config.Scare.BreathSanityLoss, "Breath", variant)
	return true
end

local function tryRustle(p: Player, root: BasePart, variant: string?): boolean
	local spot = rustleSpot(p, root)
	if spot == nil then
		return false
	end
	local kind = variant or (if math.random() < Config.Scare.RustleSnapChance then "Snap" else "Pass")
	fireLight(p, "Rustle", spot, kind)
	return true
end

local function stepAmbient(now: number)
	local c = Config.Scare
	for _, p in Players:GetPlayers() do
		local t = trackOf(p)
		if isChased(p) then
			t.lastChased = now
		end
	end
	if now < nextCheckAt then
		return
	end
	nextCheckAt = now + c.CheckSeconds
	for _, p in Players:GetPlayers() do
		local root = rootOf(p)
		if root == nil or not quietFor(p, now) then
			continue
		end
		local moving = speedOf(root) >= c.FollowMinSpeed
		if insideBuilding(root.Position) then
			local interacting = p:GetAttribute("InteractId")
			local busy = type(interacting) == "string" and interacting ~= ""
			if not busy and alone(p, root.Position) and math.random() < c.BreathChance then
				if tryBreath(p, now, rollBreath()) then
					continue
				end
			end
			if moving and canLight(p, now) and math.random() < c.FollowChance then
				fireLight(p, "Follow")
			end
		elseif moving and canLight(p, now) and (onGrass(p) or nearFoliage(root)) and math.random() < c.RustleChance then
			tryRustle(p, root)
		end
	end
end

-- Debug ----------------------------------------------------------------------

local function nearest(list: { Instance }, pos: Vector3): Instance?
	local best: Instance? = nil
	local bestDist = math.huge
	for _, inst in list do
		local center = if inst:IsA("BasePart") then inst.Position elseif inst:IsA("Model") then inst:GetBoundingBox().Position else nil
		if center and inst.Parent ~= nil then
			local d = (center - pos).Magnitude
			if d < bestDist then
				best, bestDist = inst, d
			end
		end
	end
	return best
end

local function registerDebug()
	local DebugService = services.DebugService
	if DebugService == nil then
		return
	end
	DebugService.Register("scare", function(p: Player, what: string?, arg2: string?)
		local root = rootOf(p)
		if root == nil then
			return
		end
		if what == "door" then
			local door = nearest(CollectionService:GetTagged("Door"), root.Position)
			if door == nil or not scareDoor(p, door) then
				warn("[ScareService] Không tìm được chỗ đứng sau cửa gần nhất")
				return
			end
			print(`[ScareService] Hù cửa {door:GetFullName()}`)
		elseif what == "mirror" then
			local mirror = nearest(mirrors :: any, root.Position)
			if mirror == nil then
				warn("[ScareService] Map không có gương (tag ScareMirror hoặc tên Guong)")
				return
			end
			local m = mirror :: BasePart
			local lamp = armed[m] or lampOf(m)
			if armed[m] then
				mirrorFired(m)
			end
			lockMirrorDoors(m)
			fire(p, "Mirror", mirror, lamp)
			print(`[ScareService] Hù gương {mirror:GetFullName()} (cách {math.floor(((mirror :: BasePart).Position - root.Position).Magnitude)} stud)`)
		elseif what == "ajar" then
			clearAjar(p)
			local best: Instance?, bestDoor: Instance? = nil, nil
			local bestDist = math.huge
			for _, leaf in CollectionService:GetTagged("DoorLeaf") do
				local center = centerOf(leaf)
				local door = ajarable(leaf)
				if center and door then
					local d = (center - root.Position).Magnitude
					if d < bestDist then
						best, bestDoor, bestDist = leaf, door, d
					end
				end
			end
			if best == nil or bestDoor == nil then
				warn("[ScareService] Không có cửa bản lề nào đang đóng để hé")
				return
			end
			setAjar(p, bestDoor, best)
			print(`[ScareService] Hé {best:GetFullName()} (cách {math.floor(bestDist)} stud)`)
		elseif what == "arm" then
			if arg2 == "off" then
				table.clear(armed)
				if nextArmAt ~= nil then
					nextArmAt = os.clock() + Config.Scare.MirrorRearmSeconds
				end
				print(`[ScareService] Gỡ gài mọi gương, {Config.Scare.MirrorRearmSeconds} giây sau gài lại`)
			elseif arg2 == "all" then
				-- chỉ để thử: gài cùng lúc mọi gương
				for _, mirror in mirrors do
					armMirror(mirror)
				end
			else
				-- gài gương gần nhất, gỡ gương đang gài khác (vẫn chỉ 1 gương)
				local mirror = nearest(mirrors :: any, root.Position)
				table.clear(armed)
				if mirror and armMirror(mirror :: BasePart) then
					print(`[ScareService] Gài {mirror:GetFullName()}, đèn {armed[mirror :: BasePart]:GetFullName()}`)
				end
			end
		elseif what == "rustle" then
			local variant = if arg2 == "snap" then "Snap" elseif arg2 == "pass" then "Pass" else nil
			if not tryRustle(p, root, variant) then
				warn("[ScareService] Không có bụi cây tag BuiCay quanh đây và không đứng trên cỏ")
			end
		elseif what == "breath" then
			local variant = if arg2 == "front" then "Front" elseif arg2 == "none" then "None" else "Behind"
			if not tryBreath(p, os.clock(), variant, true) then
				warn(`[ScareService] Sau lưng{if variant == "Front" then " hoặc trước mặt" else ""} không trống {Config.Scare.BreathClearance} stud`)
			end
		elseif what == "follow" then
			markBusy(p, "Follow")
			Net.FireClient("Fx", p, "Scare", "Follow")
		elseif what == "here" then
			local front = root.Position + root.CFrame.LookVector * 7
			local hit = workspace:Raycast(front + Vector3.new(0, 3, 0), Vector3.new(0, -12, 0), rayParams({ p.Character :: Instance }))
			local floor = if hit then hit.Position else front - Vector3.new(0, 3, 0)
			local spot = CFrame.lookAt(floor, Vector3.new(root.Position.X, floor.Y, root.Position.Z))
			if arg2 == "stand" then
				fireLoss(p, Config.Scare.DoorSanityLoss, "Door", spot, "Stand")
			else
				fire(p, "Door", spot)
			end
		else
			local t = trackOf(p)
			print(`[ScareService] {#mirrors} gương; {p.Name}: đã hù {t.count}/{Config.Scare.MaxPerNight} (mở cửa {t.doorCount}, cửa hé {t.ajarCount}, tỉ lệ hé lần tới {math.floor(t.ajarChance * 100 + 0.5)}%), lần trước cách {math.floor(os.clock() - math.max(t.last, t.doorLast))} giây, đang hù: {if t.ajar then "cửa hé chờ mở" else `{math.max(0, math.ceil(t.busyUntil - os.clock()))} giây`}, được hù ngay: {canScare(p, os.clock())}, vào đêm: {nightStarted ~= nil}`)
			print(`[ScareService]   tiếng động lừa {t.lightCount}/{Config.Scare.LightMaxPerNight}, được ngay: {canLight(p, os.clock())}; chỉ thấy ma {t.sightCount}/{Config.Sighting.MaxPerNight}; trong toà: {insideBuilding(root.Position)}; {#foliage} bụi cây tag BuiCay`)
			for mirror, lamp in armed do
				print(`[ScareService]   gài: {mirror:GetFullName()} → đèn {lamp:GetFullName()}`)
			end
			if next(armed) == nil and nextArmAt ~= nil then
				print(`[ScareService]   chưa gài gương nào, gài lại sau {math.max(0, math.ceil(nextArmAt - os.clock()))} giây`)
			end
			local owner = ajarOwner
			local ajar = owner and trackOf(owner).ajar
			if owner and ajar then
				print(`[ScareService]   cửa hé: {ajar.leaf:GetFullName()} cho {owner.Name}`)
			elseif ajarNextAt ~= nil then
				print(`[ScareService]   chưa có cửa hé, được hé sau {math.max(0, math.ceil(ajarNextAt - os.clock()))} giây`)
			end
		end
	end)
end

-- API cho cảnh hù do cụm khác dàn dựng (Sinh 25/12, World/BasketballService): Hold giữ chỗ để cảnh hù khác không chen
-- vào, false nếu lúc này không hù được; Lunge cho ma lao từ `spot` vào mặt; Release bỏ giữ chỗ. Như gương gài, bỏ qua
-- cooldown và giới hạn mỗi đêm nhưng vẫn tính là một lần hù.
function ScareService.Hold(p: Player, seconds: number): boolean
	local now = os.clock()
	local t = trackOf(p)
	if not Config.Scare.Enabled or p:GetAttribute("State") ~= "Alive" or isChased(p) then
		return false
	end
	-- Chỉ nhường cảnh hù có ma; đang có tiếng động lừa (sột soạt, bước chân) thì vẫn giữ chỗ được
	if now < t.busyUntil and math.max(t.last, t.doorLast, t.sightLast) >= t.lightLast then
		return false
	end
	clearAjar(p) -- cửa đang hé cho người này thì khép lại, khỏi mở ra giữa cảnh vừa giữ chỗ
	t.busyUntil = now + seconds
	return true
end

function ScareService.Release(p: Player)
	local t = tracks[p]
	if t then
		t.busyUntil = 0
	end
end

-- API cho cảnh ma ngẫu nhiên và cảnh ma sau bước task (28/12, SightingService, TaskScareService)

-- Có người khác đang gặp cảnh ở gần `pos` không: mỗi chỗ một lúc chỉ một người gặp ma
local function crowded(p: Player, pos: Vector3, now: number): boolean
	for other, t in tracks do
		if other ~= p and t.scenePos and now < t.busyUntil
			and (t.scenePos - pos).Magnitude < Config.Sighting.CrowdRange then
			return true
		end
	end
	return false
end

-- Lúc này hù được không: trong đêm, Alive, không bị dí, không có quái gần, không trong cảnh hù khác, đủ MinGapSeconds
function ScareService.IsQuiet(p: Player): boolean
	return quietFor(p, os.clock())
end

local function begin(p: Player, seconds: number, pos: Vector3, now: number)
	local t = trackOf(p)
	t.busyUntil = now + seconds
	t.scenePos = pos
end

-- Giữ chỗ cho một cảnh chỉ thấy ma, dài tối đa `seconds` giây ở `pos`. false: chưa được hù. Giới hạn riêng
-- (Config.Sighting.MaxPerNight, CooldownSeconds), tính từ lúc hết cảnh. force (debug): chỉ cần không đang trong cảnh khác
function ScareService.TrySight(p: Player, kind: string, seconds: number, pos: Vector3, force: boolean?): boolean
	local c = Config.Sighting
	local now = os.clock()
	local t = trackOf(p)
	if busy(p, now) or crowded(p, pos, now) then
		return false
	end
	if not force and (t.sightCount >= c.MaxPerNight or now - t.sightLast < c.CooldownSeconds or not quietFor(p, now)) then
		return false
	end
	t.sightLast = now + seconds
	t.sightCount += 1
	t.lastAny = kind
	begin(p, seconds, pos, now)
	return true
end

-- Như TrySight nhưng cho cảnh có jumpscare: tính như một lần hù thấy ma, cùng `kind` không ra hai lần liền
function ScareService.TryGhost(p: Player, kind: string, seconds: number, pos: Vector3, force: boolean?): boolean
	local now = os.clock()
	local t = trackOf(p)
	if busy(p, now) or crowded(p, pos, now) then
		return false
	end
	if not force and (t.lastKind == kind or not canScare(p, now)) then
		return false
	end
	t.last = now + seconds
	t.count += 1
	t.lastKind = kind
	t.lastAny = kind
	begin(p, seconds, pos, now)
	return true
end

function ScareService.Lunge(p: Player, spot: CFrame)
	fire(p, "Door", spot)
end

function ScareService.Init(s: { [string]: any })
	services = s
end

function ScareService.Start()
	for _, inst in CollectionService:GetTagged(MIRROR_TAG) do
		addMirror(inst)
	end
	CollectionService:GetInstanceAddedSignal(MIRROR_TAG):Connect(addMirror)
	for _, inst in workspace:GetDescendants() do
		if inst.Name == MIRROR_NAME then
			addMirror(inst)
		end
	end

	for _, inst in CollectionService:GetTagged(BUILDING_TAG) do
		addBuilding(inst)
	end
	CollectionService:GetInstanceAddedSignal(BUILDING_TAG):Connect(addBuilding)
	for _, inst in CollectionService:GetTagged(FOLIAGE_TAG) do
		addFoliage(inst)
	end
	CollectionService:GetInstanceAddedSignal(FOLIAGE_TAG):Connect(addFoliage)

	services.DoorService.Changed:Connect(onDoorChanged)
	Players.PlayerRemoving:Connect(function(p: Player)
		if ajarOwner == p then
			ajarOwner = nil
		end
		tracks[p] = nil
		lastDoorRoll[p] = nil
	end)
	registerDebug()

	task.spawn(function()
		local lastTick = os.clock()
		while true do
			task.wait(TICK_SECONDS)
			local now = os.clock()
			local dt = now - lastTick
			lastTick = now
			local phase = services.NightDirector and services.NightDirector.Phase()
			if phase == "Night" then
				if nightStarted == nil then
					nightStarted = now
					-- vào đêm: tính như mọi người vừa bị hù, để có StartGraceSeconds
					for _, p in Players:GetPlayers() do
						local t = trackOf(p)
						t.count = 0
						t.doorCount = 0
						t.ajarCount = 0
						t.ajarChance = Config.Scare.AjarChanceBase
						table.clear(t.ajarTried)
						t.last = now - Config.Scare.CooldownSeconds + Config.Scare.StartGraceSeconds
						t.lightCount = 0
						t.lightLast = now - Config.Scare.LightCooldownSeconds + Config.Scare.StartGraceSeconds
						t.sightCount = 0
						t.sightLast = now - Config.Sighting.CooldownSeconds + Config.Scare.StartGraceSeconds
						t.doorLast = now - Config.Scare.DoorCooldownSeconds + Config.Scare.StartGraceSeconds
						t.lastKind = nil
						t.lastAny = nil
					end
					nextCheckAt = now + Config.Scare.StartGraceSeconds
				end
				if nextArmAt == nil then
					nextArmAt = (nightStarted :: number) + Config.Scare.StartGraceSeconds
				end
				if ajarNextAt == nil then
					ajarNextAt = (nightStarted :: number) + Config.Scare.StartGraceSeconds
				end
				if Config.Scare.MirrorScare and next(armed) == nil and now >= (nextArmAt :: number) then
					nextArmAt = now + Config.Scare.MirrorRearmSeconds -- không gài được (không gương có đèn) thì thử lại sau
					armRandom()
				end
				pulseLamps()
				stepMirrors(dt, now)
				stepAjar(now)
				stepAmbient(now)
			elseif nightStarted ~= nil then
				nightStarted = nil
				nextArmAt = nil
				lastMirror = nil
				table.clear(armed)
				for _, p in Players:GetPlayers() do
					clearAjar(p)
				end
				ajarOwner = nil
				ajarNextAt = nil
			end
		end
	end)
	print(`[ScareService] {#mirrors} gương`)
end

return ScareService
