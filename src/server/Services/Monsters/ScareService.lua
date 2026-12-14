--!strict
-- Cảnh hù ngẫu nhiên (K5, Thành 02/12, bản thử). Config.Scare.
--   Cửa: người vừa mở cửa (DoorService.Changed → "Open", người Alive gần cửa nhất trong DoorOpenerRange) có
--        DoorChanceFirst (lần đầu trong đêm) / DoorChance bị hù: quái đứng yên phía bên kia khung cửa DoorStandSeconds
--        rồi biến mất, không trừ sanity (DoorSanityLoss).
--   Gương (tắt khi Config.Scare.MirrorScare = false): part tag ScareMirror hoặc tên "Guong". Hết StartGraceSeconds,
--        gài 1 gương ngẫu nhiên (mỗi lúc chỉ 1 gương): đèn phòng đó chớp tắt (LightingService.Flicker liên tục).
--        Ai nhìn vào gương gài liên tục MirrorLookSeconds là chắc chắn bị hù (bỏ qua cooldown và giới hạn đêm):
--        trong gương hiện mặt quái lao tới mặt kính; xong gương hết gài, đèn sáng lại, MirrorRearmSeconds sau gài
--        gương khác. Gương không gài: không hù.
--   Cửa hé: cả server mỗi lúc chỉ 1 cửa hé, cạnh 1 người chơi bất kì: cửa bản lề đang đóng cách người đó
--        AjarMinRange–AjarRange stud, trước mặt, nhìn thấy; mỗi (người, cánh) gieo AjarChanceFirst (người đó chưa bị
--        hù cửa hé lần nào trong đêm) / AjarChance, gieo lại sau AjarRetrySeconds; trúng thì hé AjarDegrees độ (chỉ máy
--        người đó thấy, Fx "Scare" "Ajar"; nhiều cặp trúng cùng lúc thì chọn ngẫu nhiên 1). Người đó đi xa quá
--        AjarLeaveRange (hoặc không còn Alive, bị dí, cửa bị mở/khoá) thì cửa khép lại, cửa hé chuyển sang chỗ khác.
--        Người đó mở cửa ấy ra là luôn bị hù: quái lao vào mặt, trừ SanityLoss; hù xong AjarCooldownSeconds mới có
--        cửa hé tiếp.
--   Chỉ người bị hù thấy (server gửi Fx "Scare", client Monsters/ScareFx dựng quái cục bộ), trừ SanityLoss.
--   Không hù khi: chưa vào đêm đủ StartGraceSeconds, không Alive, đang bị dí (ChasedBy), quái thật trong
--   QuietMonsterDistance, chưa hết CooldownSeconds, đã đủ MaxPerNight.
-- Lệnh debug: /debug scare door | mirror | ajar | arm [all|off] | here [stand] | info
--   door: cửa gần nhất; mirror: gương gần nhất; ajar: hé cửa gần nhất (mở ra là bị hù);
--   arm: gài gương gần nhất (all: gài mọi gương, off: gỡ hết); here [stand] (stand: kiểu mở cửa thường, đứng yên); here: quái hiện trước mặt (xem model). Bỏ qua tỉ lệ và cooldown.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local ScareService = {}

local MIRROR_TAG = "ScareMirror"
local MIRROR_NAME = "Guong"
local TICK_SECONDS = 0.25

type PlayerTrack = {
	last: number, -- os.clock() lần hù gần nhất (lúc vào đêm tính như vừa hù, để có StartGraceSeconds)
	count: number, -- số lần đã bị hù trong đêm
	doorCount: number, -- số lần bị hù kiểu mở cửa trong đêm (lần đầu dùng DoorChanceFirst)
	ajarCount: number, -- số lần bị hù kiểu cửa hé trong đêm (lần đầu dùng AjarChanceFirst)
	lookMirror: BasePart?, -- gương đang nhìn
	lookTime: number,
	ajar: Ajar?, -- cửa đang hé cho người này (cả server chỉ 1 người có)
	ajarTried: { [Instance]: number }, -- cánh cửa → os.clock() lần gieo gần nhất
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
		t = { last = 0, count = 0, doorCount = 0, ajarCount = 0, lookMirror = nil, lookTime = 0, ajar = nil, ajarTried = {} }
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

-- Có được hù người này lúc này không (bỏ qua tỉ lệ)
local function canScare(p: Player, now: number): boolean
	local c = Config.Scare
	if not c.Enabled or nightStarted == nil then
		return false
	end
	if p:GetAttribute("State") ~= "Alive" then
		return false
	end
	local chased = p:GetAttribute("ChasedBy")
	if type(chased) == "string" and chased ~= "" then
		return false
	end
	local t = trackOf(p)
	if t.count >= c.MaxPerNight or now - t.last < c.CooldownSeconds then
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

-- Gửi cảnh hù xuống client, tính cooldown và số lần; loss: sanity bị trừ (mặc định SanityLoss)
local function fireLoss(p: Player, loss: number, kind: string, ...: any)
	local t = trackOf(p)
	t.last = os.clock()
	t.count += 1
	Net.FireClient("Fx", p, "Scare", kind, ...)
	local sanity = services.SanityService
	if sanity and loss > 0 then
		sanity.Change(p, -loss, "scare")
	end
end

local function fire(p: Player, kind: string, ...: any)
	fireLoss(p, Config.Scare.SanityLoss, kind, ...)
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

local function nearestOpener(door: Instance): Player?
	local center = if door:IsA("Model") then (door :: Model):GetBoundingBox().Position elseif door:IsA("BasePart") then (door :: BasePart).Position else nil
	if center == nil then
		return nil
	end
	local best: Player? = nil
	local bestDist = Config.Scare.DoorOpenerRange
	for _, p in Players:GetPlayers() do
		local root = rootOf(p)
		if root then
			local d = (root.Position - center).Magnitude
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
		fireLoss(p, Config.Scare.DoorSanityLoss, "Door", spot, "Stand")
	end
	return true
end

local function onDoorChanged(door: Instance, state: string)
	if state ~= "Open" then
		return
	end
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
	if not Config.Scare.DoorScare or not canScare(p, os.clock()) then
		return -- hù ngẫu nhiên khi mở cửa thường đã tắt (Thành 15/12); cửa hé ở trên vẫn hù
	end
	local chance = if t.doorCount == 0 then Config.Scare.DoorChanceFirst else Config.Scare.DoorChance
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
local function ajarable(leaf: Instance): Instance?
	if leaf:GetAttribute("Open") ~= false or not hasHinge(leaf) then
		return nil
	end
	local door = services.DoorService.DoorOf(leaf)
	if door == nil or door:GetAttribute("Open") == true or door:GetAttribute("Locked") == true or door:GetAttribute("LoaiCua") == "CuaSo" then
		return nil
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
	if ajarNextAt == nil or now < ajarNextAt then
		return
	end
	-- gom mọi (người, cánh) hợp lệ và gieo trúng tỉ lệ, rồi chọn ngẫu nhiên 1: cửa hé cạnh 1 người chơi bất kì
	local candidates: { { p: Player, door: Instance, leaf: Instance } } = {}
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
		local chance = if t.ajarCount == 0 then c.AjarChanceFirst else c.AjarChance
		local look = services.FlashlightService.Look(p)
		local ignore: { Instance } = {}
		if p.Character then
			table.insert(ignore, p.Character)
		end
		for _, leaf in leaves do
			local center = centerOf(leaf)
			if center == nil then
				continue
			end
			local offset = center - head
			local dist = offset.Magnitude
			if dist > c.AjarRange or dist < c.AjarMinRange then
				continue
			end
			local tried = t.ajarTried[leaf]
			if tried and now - tried < c.AjarRetrySeconds then
				continue
			end
			if look:Dot(offset.Unit) < 0.5 then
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
			t.ajarTried[leaf] = now
			if math.random() < chance then
				table.insert(candidates, { p = p, door = door, leaf = leaf })
			end
		end
	end
	if #candidates == 0 then
		return
	end
	local pick = candidates[math.random(#candidates)]
	setAjar(pick.p, pick.door, pick.leaf)
end

-- Gương ----------------------------------------------------------------------

local function addMirror(inst: Instance)
	if inst:IsA("BasePart") and not table.find(mirrors, inst) then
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
	local hit = workspace:Raycast(head, offset + offset.Unit * 0.5, params)
	return hit ~= nil and (hit.Instance == mirror or hit.Instance:IsDescendantOf(mirror))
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

-- Đèn của phòng có gương: đèn tag PowerGrid/FlickerLight (có Light bên trong) gần nhất ở phía mặt soi
local function lampOf(mirror: BasePart): Instance?
	local out = openNormal(mirror)
	local best: Instance? = nil
	local bestDist = Config.Scare.MirrorLampRange
	local seen: { [Instance]: boolean } = {}
	for _, tag in { "PowerGrid", "FlickerLight" } do
		for _, lamp in CollectionService:GetTagged(tag) do
			if seen[lamp] or lamp:FindFirstChildWhichIsA("Light", true) == nil then
				continue
			end
			seen[lamp] = true
			local pos = lampPosition(lamp)
			if pos and (pos - mirror.Position):Dot(out) > 0 then
				local d = (pos - mirror.Position).Magnitude
				if d < bestDist then
					best, bestDist = lamp, d
				end
			end
		end
	end
	return best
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

-- Gài 1 gương ngẫu nhiên (ưu tiên khác gương vừa hù; gương không có đèn thì thử gương khác)
local function armRandom()
	local pool: { BasePart } = {}
	for _, mirror in mirrors do
		if mirror.Parent ~= nil and mirror ~= lastMirror then
			table.insert(pool, mirror)
		end
	end
	if #pool == 0 and lastMirror and lastMirror.Parent ~= nil then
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
		-- gương gài: chắc chắn hù (chỉ cần còn Alive, không bị dí)
		local chased = p:GetAttribute("ChasedBy")
		if p:GetAttribute("State") ~= "Alive" or (type(chased) == "string" and chased ~= "") then
			continue
		end
		local lamp = armed[mirror]
		mirrorFired(mirror) -- hết gài: đèn thôi chớp (client tắt hẳn đèn trong lúc hù rồi trả về bình thường)
		t.lookMirror, t.lookTime = nil, 0
		fire(p, "Mirror", mirror, lamp)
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
			print(`[ScareService] {#mirrors} gương; {p.Name}: đã hù {t.count}/{Config.Scare.MaxPerNight} (cửa {t.doorCount}, cửa hé {t.ajarCount}), lần trước cách {math.floor(os.clock() - t.last)} giây, được hù ngay: {canScare(p, os.clock())}, vào đêm: {nightStarted ~= nil}`)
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

	services.DoorService.Changed:Connect(onDoorChanged)
	Players.PlayerRemoving:Connect(function(p: Player)
		if ajarOwner == p then
			ajarOwner = nil
		end
		tracks[p] = nil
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
						table.clear(t.ajarTried)
						t.last = now - Config.Scare.CooldownSeconds + Config.Scare.StartGraceSeconds
					end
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
