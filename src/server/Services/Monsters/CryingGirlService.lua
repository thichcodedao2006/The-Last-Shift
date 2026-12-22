--!strict
-- Bé gái khóc trong góc phòng (K5, Sinh 22/12). Config.CryingGirl.
--   Trong đêm, mỗi lúc cả server có một bé ngồi khóc ở góc một phòng ngẫu nhiên (điểm IntruderPoint, Kieu = "Phong"),
--   ngoài tầm nhìn của mọi người. Cửa vừa được mở khoá thì bé có thể chuyển vào phòng đó.
--   Bấm E một lần: Mood "Cry" → "Quiet", Caller = người bấm. Người đó quay đi quá TurnDegrees là bị vồ: trừ SanityLoss.
--   Mỗi người chỉ bị vồ một lần mỗi đêm (Attribute CryGirlDone); bị rồi thì đêm đó không thấy, không nghe bé nữa.
--   Người bấm bị dí, gục, chết hoặc thoát thì bé biến mất, không hù.
-- Server chỉ đặt một Part vô hình tag CryGirl; model, tiếng khóc, câu thoại và cú vồ do client Monsters/CryingGirlFx lo.
-- Lệnh debug: /debug girl → gọi bé tới góc phòng gần nhất (người gõ được bị vồ lại) | /debug girl off → cho biến mất | /debug girl info
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local CryingGirlService = {}

local TAG = "CryGirl"
local DONE = "CryGirlDone" -- trên Player: đêm nay đã bị vồ
local POINT_TAG = "IntruderPoint"
local DOOR_TAG = "Door"
local TICK_SECONDS = 0.1
local BODY = Vector3.new(2, 2.4, 2) -- khung bấm E, cũng là chỗ trống cần có ở góc
local WALL_DOT = 0.3 -- hai mặt tường lệch nhau gần vuông góc mới tính là góc phòng
local SAME_FLOOR = 6 -- stud: cửa và điểm trong phòng lệch cao hơn mức này là khác tầng
local SCAN_DIRECTIONS = 24
local SEE_THROUGH = 0.5 -- part trong hơn mức này không tính là tường
local WALL_SLACK = 0.3 -- stud: tường ở trên cao được lệch vào trong bấy nhiêu so với chỗ chạm ở dưới
local HEAD_HEIGHT = 5 -- stud: tường phải cao hơn mức này (loại tủ, bàn)

local services: { [string]: any } = {}
local anchor: Part? = nil
local caller: Player? = nil
local nightStarted: number? = nil
local nextAt = 0
local nearAt = 0 -- lần cuối có người ở gần
local quietAt = 0
local doorLocked: { [Instance]: boolean } = {}
local scared: { [number]: boolean } = {} -- UserId đã bị vồ trong đêm (thoát ra vào lại vẫn tính)

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function isChased(p: Player): boolean
	local chased = p:GetAttribute("ChasedBy")
	return type(chased) == "string" and chased ~= ""
end

local function canBeScared(p: Player): boolean
	return p.Parent ~= nil and p:GetAttribute("State") == "Alive" and not isChased(p)
end

local function setScared(p: Player, value: boolean)
	scared[p.UserId] = if value then true else nil
	p:SetAttribute(DONE, if value then true else nil)
end

local function resetScared()
	table.clear(scared)
	for _, p in Players:GetPlayers() do
		p:SetAttribute(DONE, nil)
	end
end

-- Còn ai chưa bị vồ đêm nay không
local function anyoneLeft(): boolean
	for _, p in services.NightDirector.Players() do
		if not scared[p.UserId] and p:GetAttribute("State") ~= "Dead" then
			return true
		end
	end
	return false
end

local function flat(v: Vector3): Vector3?
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-3 then f.Unit else nil
end

local function worldParams(): RaycastParams
	local ignore: { Instance } = {}
	for _, p in services.NightDirector.Players() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return params
end

-- Tìm chỗ -------------------------------------------------------------------

local function onDoor(part: Instance): boolean
	local node: Instance? = part
	while node and node ~= workspace do
		if CollectionService:HasTag(node, DOOR_TAG) then
			return true
		end
		node = node.Parent
	end
	return false
end

-- Mặt tường đứng nhìn thấy được, không phải cửa hay khối chắn vô hình (ChanLeo_*); trả về điểm chạm và pháp tuyến nằm ngang
local function wallHit(from: Vector3, direction: Vector3, params: RaycastParams): (Vector3?, Vector3?)
	local hit = workspace:Raycast(from, direction, params)
	if hit == nil or math.abs(hit.Normal.Y) > 0.2 or hit.Instance.Transparency > SEE_THROUGH or onDoor(hit.Instance) then
		return nil, nil
	end
	return hit.Position, flat(hit.Normal)
end

-- Góc phòng nhìn thấy từ `origin`: CFrame đặt trên sàn, quay mặt ra giữa phòng
local function cornerNear(origin: Vector3, params: RaycastParams): CFrame?
	local c = Config.CryingGirl
	local eye = origin + Vector3.new(0, 1.5, 0)
	local offset = math.random() * math.pi * 2
	for i = 0, SCAN_DIRECTIONS - 1 do
		local angle = offset + i / SCAN_DIRECTIONS * math.pi * 2
		local at, normal = wallHit(eye, Vector3.new(math.cos(angle), 0, math.sin(angle)) * c.CornerReach, params)
		if at == nil or normal == nil then
			continue
		end
		local along = at + normal * c.CornerGap
		for _, side in { 1, -1 } do
			local tangent = Vector3.yAxis:Cross(normal) * side
			local at2, normal2 = wallHit(along, tangent * c.CornerReach, params)
			if at2 == nil or normal2 == nil or math.abs(normal:Dot(normal2)) > WALL_DOT then
				continue
			end
			local spot = at2 + normal2 * c.CornerGap
			local floor = workspace:Raycast(spot, Vector3.new(0, -5, 0), params)
			if floor == nil or floor.Normal.Y < 0.95 or math.abs(floor.Position.Y - (origin.Y - 1)) > 1 then
				continue
			end
			local ground = floor.Position
			local high = ground + Vector3.new(0, HEAD_HEIGHT, 0)
			local wall1 = wallHit(high, -normal * (c.CornerGap + WALL_SLACK), params)
			local wall2 = wallHit(high, -normal2 * (c.CornerGap + WALL_SLACK), params)
			if wall1 == nil or wall2 == nil then -- phía trên không còn mặt tường đó: chạm phải bàn, tủ
				continue
			end
			local facing = (normal + normal2).Unit
			local chest = ground + Vector3.new(0, 1.5, 0)
			if workspace:Raycast(chest, facing * c.CornerOpen, params) or workspace:Raycast(eye, chest - eye, params) then
				continue
			end
			local overlap = OverlapParams.new()
			overlap.FilterType = Enum.RaycastFilterType.Exclude
			overlap.FilterDescendantsInstances = params.FilterDescendantsInstances
			overlap.RespectCanCollide = true
			local frame = CFrame.lookAlong(ground, facing)
			if #workspace:GetPartBoundsInBox(frame * CFrame.new(0, BODY.Y / 2 + 0.3, 0), Vector3.new(1.6, BODY.Y, 1.6), overlap) > 0 then
				continue -- có đồ đạc trong góc
			end
			return frame
		end
	end
	return nil
end

-- Bé không được hiện ra ngay trước mắt ai, cũng không quá gần
local function hiddenFromAll(spot: Vector3, minRange: number, params: RaycastParams): boolean
	for _, p in services.NightDirector.Players() do
		local root = rootOf(p)
		if root then
			local eye = root.Position + Vector3.new(0, 1.5, 0)
			local chest = spot + Vector3.new(0, 1.5, 0)
			if (root.Position - spot).Magnitude < minRange then
				return false
			end
			if workspace:Raycast(eye, chest - eye, params) == nil then
				return false
			end
		end
	end
	return true
end

local function roomPoints(): { BasePart }
	local list: { BasePart } = {}
	for _, point in CollectionService:GetTagged(POINT_TAG) do
		if point:IsA("BasePart") and point:GetAttribute("Kieu") == "Phong" and point:IsDescendantOf(workspace) then
			table.insert(list, point)
		end
	end
	return list
end

local function shuffle(list: { BasePart })
	for i = #list, 2, -1 do
		local j = math.random(i)
		list[i], list[j] = list[j], list[i]
	end
end

local function randomSpot(): CFrame?
	local c = Config.CryingGirl
	local params = worldParams()
	local points = roomPoints()
	shuffle(points)
	for _, point in points do
		local near = false
		for _, p in services.NightDirector.Players() do
			local root = rootOf(p)
			if root and not scared[p.UserId] and canBeScared(p) and (root.Position - point.Position).Magnitude <= c.MaxPlayerRange then
				near = true
				break
			end
		end
		local spot = if near and not services.WorldService.IsSafe(point.Position) then cornerNear(point.Position, params) else nil
		if spot and hiddenFromAll(spot.Position, c.MinPlayerRange, params) then
			return spot
		end
	end
	return nil
end

-- Góc phòng gần `position` nhất trong tầm `range`. minRange nil: không cần khuất mắt người chơi (lệnh debug)
local function spotNear(position: Vector3, range: number, minRange: number?): CFrame?
	local params = worldParams()
	local points = roomPoints()
	table.sort(points, function(a, b)
		return (a.Position - position).Magnitude < (b.Position - position).Magnitude
	end)
	for _, point in points do
		if (point.Position - position).Magnitude > range then
			break
		end
		if minRange and math.abs(point.Position.Y - position.Y) > SAME_FLOOR then
			continue
		end
		local spot = cornerNear(point.Position, params)
		if spot and (minRange == nil or hiddenFromAll(spot.Position, minRange, params)) then
			return spot
		end
	end
	return nil
end

-- Hiện và biến mất -----------------------------------------------------------

local function clear(waitSeconds: number)
	if anchor then
		anchor:Destroy()
	end
	anchor = nil
	caller = nil
	nextAt = os.clock() + waitSeconds
end

local function spawnAt(spot: CFrame)
	clear(0)
	local part = Instance.new("Part")
	part.Name = "CryGirlAnchor"
	part.Size = BODY
	part.CFrame = spot * CFrame.new(0, BODY.Y / 2, 0)
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Transparency = 1
	part:SetAttribute("Mood", "Cry")
	CollectionService:AddTag(part, TAG)
	part.Parent = workspace
	anchor = part
	nearAt = os.clock()
end

local function onCall(p: Player, target: Instance)
	if target ~= anchor or target:GetAttribute("Mood") ~= "Cry" then
		return
	end
	caller = p
	quietAt = os.clock()
	target:SetAttribute("Caller", p.UserId) -- ghi trước Mood: client đọc Caller khi Mood đổi
	target:SetAttribute("Mood", "Quiet")
	services.InteractionService.SetEnabled(target, false)
end

local function turnedAway(p: Player, part: BasePart): boolean
	local root = rootOf(p)
	local look = flat(services.FlashlightService.Look(p))
	local toGirl = root and flat(part.Position - root.Position)
	if look == nil or toGirl == nil then
		return false
	end
	return look:Dot(toGirl) < math.cos(math.rad(Config.CryingGirl.TurnDegrees))
end

local function stepQuiet(part: Part, now: number)
	local c = Config.CryingGirl
	local p = caller
	if p == nil or not canBeScared(p) or now - quietAt > c.QuietMaxSeconds then
		clear(c.RespawnSeconds)
		return
	end
	if turnedAway(p, part) then
		Net.FireClient("Fx", p, "CryGirl", part)
		clear(c.RespawnSeconds)
		setScared(p, true)
		services.SanityService.Change(p, -c.SanityLoss, "scare")
	end
end

local function stepCry(part: Part, now: number)
	local c = Config.CryingGirl
	for _, p in services.NightDirector.Players() do
		local root = rootOf(p)
		if root and not scared[p.UserId] and (root.Position - part.Position).Magnitude <= c.NearRange then
			nearAt = now
			return
		end
	end
	if now - nearAt > c.StaySeconds then
		clear(0)
	end
end

local function step()
	local c = Config.CryingGirl
	local now = os.clock()
	if not c.Enabled or services.NightDirector.Phase() ~= "Night" then
		nightStarted = nil
		if anchor then
			clear(0)
		end
		return
	end
	if nightStarted == nil then
		nightStarted = now
		nextAt = now + c.StartGraceSeconds
		resetScared()
	end
	local part = anchor
	if not anyoneLeft() then
		if part then
			clear(0)
		end
		return
	end
	if part == nil then
		if now >= nextAt then
			nextAt = now + c.RetrySeconds
			local spot = randomSpot()
			if spot then
				spawnAt(spot)
			end
		end
	elseif part:GetAttribute("Mood") == "Quiet" then
		stepQuiet(part, now)
	else
		stepCry(part, now)
	end
end

-- Cửa vừa mở khoá: bé có thể chuyển vào phòng sau cửa đó
local function onDoorChanged(door: Instance, state: string)
	local was = doorLocked[door]
	doorLocked[door] = if state == "Locked" then true else nil
	local c = Config.CryingGirl
	if not was or state == "Locked" or nightStarted == nil or os.clock() - nightStarted < c.StartGraceSeconds then
		return
	end
	if not anyoneLeft() or (anchor == nil and os.clock() < nextAt) then
		return -- ai cũng bị vồ rồi, hoặc vừa hù xong
	end
	if anchor and (caller ~= nil or os.clock() - nearAt < 1) then
		return -- đang có người ở cạnh bé
	end
	if not door:IsA("PVInstance") or math.random() > c.UnlockChance then
		return
	end
	local spot = spotNear(door:GetPivot().Position, c.UnlockRange, c.UnlockMinPlayerRange)
	if spot then
		spawnAt(spot)
	end
end

local function debugCommand(p: Player, action: string?)
	if action == "off" then
		clear(Config.CryingGirl.RespawnSeconds)
		return
	end
	if action == "info" then
		local part = anchor
		print(`[CryingGirl] {if part then `{part.Position}, Mood={part:GetAttribute("Mood")}` else `chưa có, còn {math.ceil(nextAt - os.clock())} giây`}`)
		return
	end
	local root = rootOf(p)
	local spot = root and spotNear(root.Position, math.huge, nil)
	if spot == nil then
		error("Không tìm được góc phòng trống nào")
	end
	setScared(p, false)
	spawnAt(spot)
	print(`[CryingGirl] Bé ở {spot.Position}`)
end

function CryingGirlService.Init(s: { [string]: any })
	services = s
end

function CryingGirlService.Start()
	services.InteractionService.Register(TAG, {
		HoldSeconds = 0,
		MaxDistance = Config.CryingGirl.InteractRange,
		Text = "Talk to her",
		Tap = function(_target: Instance): boolean
			return true
		end,
		CanUse = function(p: Player, target: Instance): boolean
			return target:GetAttribute("Mood") == "Cry" and not scared[p.UserId] and not isChased(p)
		end,
		OnComplete = onCall,
	})
	Players.PlayerAdded:Connect(function(p)
		if scared[p.UserId] then
			p:SetAttribute(DONE, true)
		end
	end)
	for _, door in CollectionService:GetTagged(DOOR_TAG) do
		if door:GetAttribute("Locked") == true then
			doorLocked[door] = true
		end
	end
	services.DoorService.Changed:Connect(onDoorChanged)
	services.DebugService.Register("girl", debugCommand)
	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			step()
		end
	end)
end

return CryingGirlService
