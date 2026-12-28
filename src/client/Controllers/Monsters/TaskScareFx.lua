--!strict
-- Cảnh kinh dị gắn với task Đêm 1, phía client (K5, 26/12). Config.TaskScare.
-- Server TaskScareService gửi Fx "TaskScare", cảnh, TaskNode cho đúng người đang làm task. Mọi thứ ở đây chỉ dựng trên
-- máy người đó: tiếng, bóng người, đèn, nước, cánh cửa. Trạng thái thật của map không đổi.
-- Bóng người dùng ScareFx.Silhouette: hình đen đặc, không thấy mặt, không máu.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local TaskScareFx = {}

local C = Config.TaskScare
local LEAF_TAG = "DoorLeaf"
local DOOR_TAG = "Door"
local LAMP_TAG = "PowerGrid"
local DOOR_SOUND = "Mot_CuaKeo"
local STINGER = "Hu_ThoHienMa"
local WHISPER = "Mot_ThiTham"
local SWITCH_SOUND = "Mot_CongTac"
local TASK_LAMP_TAG = "DenTheoTask"
local DARK = Color3.fromRGB(35, 35, 35) -- mặt đèn pha lúc tắt
local WATER = Color3.fromRGB(10, 12, 14)

type Lamp = { lights: { [Light]: number }, faces: { [BasePart]: Color3 }, position: Vector3 }

local player = Players.LocalPlayer
local controllers: { [string]: any } = {}

-- Dùng chung ------------------------------------------------------------------

local function rootPart(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function flat(v: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-3 then f.Unit else Vector3.zAxis
end

local function lookFlat(): Vector3
	return flat(workspace.CurrentCamera.CFrame.LookVector)
end

local function characters(): { Instance }
	local list: { Instance } = {}
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(list, other.Character)
		end
	end
	return list
end

local function rayParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = characters()
	params.RespectCanCollide = true
	return params
end

-- Mặt sàn tại pos nếu đủ chỗ cho một người đứng và camera nhìn thấy cả chân lẫn thân.
-- low: độ cao thấp nhất phải nhìn thấy (stud, mặc định 1.5 là tới chân)
local function standAt(pos: Vector3, low: number?): Vector3?
	local params = rayParams()
	local hit = workspace:Raycast(pos + Vector3.new(0, 2, 0), Vector3.new(0, -14, 0), params)
	if hit == nil then
		return nil
	end
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = characters()
	overlap.RespectCanCollide = true
	if #workspace:GetPartBoundsInBox(CFrame.new(hit.Position + Vector3.new(0, 4, 0)), Vector3.new(2, 6, 2), overlap) > 0 then
		return nil
	end
	local eye = workspace.CurrentCamera.CFrame.Position
	for _, height in { low or 1.5, 5 } do
		if workspace:Raycast(eye, hit.Position + Vector3.new(0, height, 0) - eye, params) then
			return nil
		end
	end
	return hit.Position
end

local function playing(minigame: string): boolean
	return player:GetAttribute("InteractMinigame") == minigame
end

local function vatOf(node: Instance, name: string?): Instance?
	local link = node:FindFirstChild(name or "Vat")
	return if link and link:IsA("ObjectValue") then link.Value else nil
end

local function centerOf(inst: Instance): Vector3?
	if inst:IsA("Model") then
		return inst:GetBoundingBox().Position
	end
	return if inst:IsA("BasePart") then inst.Position else nil
end

-- Đèn chỉnh qua Brightness: LightingService dùng Enabled cho mất điện và chập chờn
local function lampOf(inst: Instance): Lamp
	local lamp: Lamp = { lights = {}, faces = {}, position = centerOf(inst) or Vector3.zero }
	local list = inst:GetDescendants()
	table.insert(list, inst)
	for _, d in list do
		if d:IsA("Light") then
			lamp.lights[d] = d.Brightness
		elseif d:IsA("BasePart") and d.Material == Enum.Material.Neon then
			lamp.faces[d] = d.Color
		end
	end
	return lamp
end

local function setLamp(lamp: Lamp, scale: number)
	for light, brightness in lamp.lights do
		light.Brightness = brightness * scale
	end
	for face, color in lamp.faces do
		face.Color = if scale > 0 then color else DARK
	end
end

local function localPart(name: string, size: Vector3, cframe: CFrame): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Parent = workspace
	return part
end

local function spotLight(parent: BasePart, c: any)
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Front
	light.Color = c.LightColor
	light.Brightness = c.LightBrightness
	light.Range = c.LightRange
	light.Angle = c.LightAngle
	light.Shadows = true
	light.Parent = parent
end

-- Shelf: bước chân sau lưng, cửa đóng -------------------------------------------

-- Cánh bản lề đang mở gần nhất tự sập lại. Server vẫn coi cửa đang mở, nên người chơi tới gần (hoặc hết giờ) thì cánh
-- kẽo kẹt mở về đúng chỗ, khỏi lệch với cửa thật
local function slamDoor(from: Vector3)
	local c = C.Shelf
	local leaf: PVInstance? = nil
	local near = c.DoorRange
	for _, inst in CollectionService:GetTagged(LEAF_TAG) do
		if inst:IsA("PVInstance") and inst:GetAttribute("Open") == true and inst:FindFirstChild("BanLe", true) then
			local distance = (inst:GetPivot().Position - from).Magnitude
			if distance < near then
				leaf, near = inst, distance
			end
		end
	end
	if leaf == nil then
		-- Không có cánh nào đang mở: chỉ nghe tiếng cửa đóng ở cửa gần nhất
		local at: Vector3? = nil
		for _, door in CollectionService:GetTagged(DOOR_TAG) do
			local center = if door:IsDescendantOf(workspace) then centerOf(door) else nil
			if center and (center - from).Magnitude < near then
				at, near = center, (center - from).Magnitude
			end
		end
		if at then
			controllers.Audio.PlayAt(DOOR_SOUND, at)
		end
		return
	end

	local node = leaf :: PVInstance
	local huong: any = nil
	local goc: any = nil
	local current: Instance? = node
	while current and current ~= workspace do
		huong = huong or current:GetAttribute("HuongMo")
		goc = goc or current:GetAttribute("GocMo")
		current = current.Parent
	end
	local open = node:GetPivot()
	local pivot = (node:FindFirstChild("BanLe", true) :: Attachment).WorldPosition
	local angle = (if huong == -1 then -1 else 1) * math.rad(if type(goc) == "number" then goc else Config.Door.SwingDegrees)
	local alpha = Instance.new("NumberValue")
	alpha.Changed:Connect(function(a: number)
		if node:GetAttribute("Open") == true then -- có người đóng cửa thật thì để server lo
			node:PivotTo(CFrame.new(pivot) * CFrame.Angles(0, angle * a, 0) * CFrame.new(-pivot) * open)
		end
	end)
	controllers.Audio.PlayAt(DOOR_SOUND, open.Position)
	TweenService:Create(alpha, TweenInfo.new(c.DoorSlamSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Value = 1 }):Play()
	local started = os.clock()
	repeat
		task.wait(0.1)
		local root = rootPart()
	until os.clock() - started >= c.DoorHoldSeconds
		or (os.clock() - started > 1 and root ~= nil and (root.Position - pivot).Magnitude < c.DoorReopenRange)
	local back = TweenService:Create(alpha, TweenInfo.new(c.DoorReopenSeconds, Enum.EasingStyle.Sine), { Value = 0 })
	back:Play()
	back.Completed:Wait()
	alpha:Destroy()
end

local function shelf()
	local c = C.Shelf
	task.wait(c.DelaySeconds)
	local root = rootPart()
	if root == nil or not playing("MG7") then
		return
	end
	local back = -lookFlat()
	local from = c.StepFrom
	local hit = workspace:Raycast(root.Position, back * from, rayParams())
	if hit then
		from = math.max(hit.Distance - 1, c.StepTo)
	end
	for i = 1, c.Steps do
		if not playing("MG7") then
			break
		end
		local progress = (i - 1) / (c.Steps - 1)
		local distance = from + (c.StepTo - from) * progress
		local sound = controllers.Audio.PlayAt("Hu_BuocTheo", root.Position + back * distance - Vector3.new(0, 2.5, 0))
		if sound then
			sound:SetVolume(c.StepVolumeFrom + (c.StepVolumeTo - c.StepVolumeFrom) * progress)
		end
		task.wait(c.StepSeconds)
	end
	while playing("MG7") do
		task.wait(0.1)
	end
	task.wait(c.DoorDelaySeconds)
	slamDoor(root.Position)
end

-- Knock: gõ cửa từ bên trong ------------------------------------------------------

local function knock(node: Instance)
	local c = C.Knock
	local door = vatOf(node)
	local center = door and centerOf(door)
	local root = rootPart()
	if center == nil or root == nil then
		return
	end
	local inside = center + flat(center - root.Position) * c.Inside
	local handles: { any } = {}
	task.wait(c.DelaySeconds)
	while playing("MG8") do
		local pins = player:GetAttribute("LockPins")
		local gap = c.GapByPins[(if type(pins) == "number" then pins else 0) + 1]
		if gap == nil then
			break -- chốt cuối vừa ăn: im bặt
		end
		local handle = controllers.Audio.PlayAt("Hu_GoCua", inside)
		if handle then
			table.insert(handles, handle)
		end
		local at = os.clock()
		while os.clock() - at < gap and playing("MG8") and player:GetAttribute("LockPins") == pins do
			task.wait()
		end
	end
	for _, handle in handles do
		handle:Stop(0.05)
	end
end

-- Taps: vòi tự mở, nước đen ---------------------------------------------------------

local function taps(node: Instance)
	local c = C.Taps
	local root = rootPart()
	if root == nil then
		return
	end
	task.wait(c.DelaySeconds)
	local streams: { Instance } = {}
	local sounds: { any } = {}
	for _, other in CollectionService:GetTagged("TaskNode") do
		if other:GetAttribute("Nhom") ~= node:GetAttribute("Nhom") or not other:IsDescendantOf(workspace) then
			continue
		end
		local vat = vatOf(other)
		local mouth = vat and vat:FindFirstChild("MiengVoi", true)
		if not (mouth and mouth:IsA("Attachment")) or (mouth.WorldPosition - root.Position).Magnitude > c.Range then
			continue
		end
		local length = c.StreamLength
		local stream = localPart("TapStream", Vector3.new(length, c.StreamWidth, c.StreamWidth),
			CFrame.new(mouth.WorldPosition + Vector3.new(0, c.StreamTop - length / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2))
		stream.Shape = Enum.PartType.Cylinder
		stream.Material = Enum.Material.SmoothPlastic
		stream.Color = WATER
		table.insert(streams, stream)
		local drip = mouth:FindFirstChildWhichIsA("ParticleEmitter")
		if drip then
			local spray = drip:Clone()
			spray.Color = ColorSequence.new(WATER)
			spray.LightEmission = 0
			spray.Rate = c.SprayRate
			spray.SpreadAngle = Vector2.new(12, 12)
			spray.Enabled = true
			spray.Parent = mouth
			table.insert(streams, spray)
		end
		local sound = controllers.Audio.Attach("Vat_NuocXa", mouth)
		if sound then
			table.insert(sounds, sound)
		end
	end
	task.wait(c.FlowSeconds)
	for _, stream in streams do
		stream:Destroy()
	end
	for _, sound in sounds do
		sound:Stop(0.15)
	end
end

-- Bike: đèn xe tự bật ----------------------------------------------------------------

local function wheelOf(bike: Instance, section: string): BasePart?
	local model = bike:FindFirstChild(section, true)
	local wheel = model and model:FindFirstChild("Wheel")
	return if wheel and wheel:IsA("BasePart") then wheel else nil
end

local function bike(node: Instance)
	local c = C.Bike
	local vat = vatOf(node)
	local front = vat and wheelOf(vat, "FrontSection")
	local rear = vat and wheelOf(vat, "RearSection")
	if front == nil or rear == nil then
		return
	end
	task.wait(c.DelaySeconds)
	local dir = flat(front.Position - rear.Position)
	local at = front.Position + Vector3.new(0, c.LampHeight, 0) + dir * c.LampForward
	local hide: (() -> ())? = nil
	local side = dir:Cross(Vector3.yAxis)
	for _, offset in c.FigureSpots do
		local feet = standAt(at + dir * offset.Y + side * offset.X)
		if feet then
			hide = controllers.ScareFx.Silhouette(feet)
			break
		end
	end
	local lamp = localPart("BikeLamp", Vector3.one * 0.3, CFrame.lookAt(at, at + dir))
	lamp.Shape = Enum.PartType.Ball
	lamp.Material = Enum.Material.Neon
	lamp.Color = c.LightColor
	spotLight(lamp, c)
	controllers.Audio.PlayAt("Hu_CoiXe", at)
	task.wait(c.ShowSeconds)
	lamp:Destroy()
	if hide then
		hide()
	end
end

-- Flood: đèn pha tắt dần, bóng người lại gần --------------------------------------------

local function flood(node: Instance)
	local c = C.Flood
	local vat = vatOf(node)
	local root = rootPart()
	if vat == nil or vat.Parent == nil or root == nil then
		return
	end
	local lamps: { Lamp } = {}
	for _, inst in vat.Parent:GetChildren() do
		if inst:GetAttribute("DenPha") == true then
			table.insert(lamps, lampOf(inst))
		end
	end
	if #lamps == 0 then
		return
	end
	table.sort(lamps, function(a: Lamp, b: Lamp): boolean
		return (a.position - root.Position).Magnitude > (b.position - root.Position).Magnitude
	end)
	for _, lamp in lamps do
		task.wait(c.OffGapSeconds)
		setLamp(lamp, 0)
		controllers.Audio.PlayAt("Hu_DenPhaTat", lamp.position)
	end

	-- Cột gần nhất chớp lại. Bóng người đứng xa trong hướng rọi của đèn, rồi tiến về người chơi
	local last = lamps[#lamps]
	local light = next(last.lights)
	local head = light and light.Parent
	if not (light and head and head:IsA("BasePart")) then
		return
	end
	local beam = flat(head.CFrame:VectorToWorldSpace(Vector3.FromNormalId((light :: any).Face)))
	local far = Vector3.new(last.position.X, root.Position.Y, last.position.Z) + beam * c.FarDistance
	task.wait(c.DarkSeconds)
	local waited = os.clock()
	while os.clock() - waited < c.LookWaitSeconds
		and lookFlat():Dot(flat(far - workspace.CurrentCamera.CFrame.Position)) < c.LookDot do
		task.wait()
	end
	for i, share in c.Approach do
		local here = rootPart()
		if here == nil then
			break
		end
		local toward = flat(far - here.Position)
		local reach = (far - here.Position).Magnitude
		local distance = math.max(reach * share, c.NearDistance)
		local feet = standAt(here.Position + toward * distance)
		local hide = if feet then controllers.ScareFx.Silhouette(feet) else nil
		setLamp(last, c.FlashBoost)
		if i == #c.Approach and hide then
			controllers.Audio.PlayStinger(STINGER)
		end
		task.wait(c.FlashSeconds)
		setLamp(last, 0)
		if hide then
			hide()
		end
		task.wait(c.FlashGapSeconds)
	end
end

-- Speakers, Stage: loa thì thầm, bóng người trên sân khấu ----------------------------------

local function speakers(node: Instance)
	local c = C.Speakers
	local micro: Instance? = nil
	for _, other in CollectionService:GetTagged("TaskNode") do
		if other:IsDescendantOf(workspace) and other:GetAttribute("Nhom") == node:GetAttribute("Nhom")
			and other:GetAttribute("Step") == c.MicroStep then
			micro = other
		end
	end
	task.wait(c.DelaySeconds)
	local sounds: { any } = {}
	for _, name in { "Loa1", "Loa2" } do
		local speaker = vatOf(node, name)
		local part = speaker and (if speaker:IsA("BasePart") then speaker else speaker:FindFirstChildWhichIsA("BasePart", true))
		if part then
			for _, id in { "Hu_LoaRe", "Hu_LoaThiTham" } do
				local sound = controllers.Audio.Attach(id, part)
				if sound then
					table.insert(sounds, sound)
				end
			end
		end
	end
	local started = os.clock()
	while os.clock() - started < c.MaxSeconds and not (micro and micro:GetAttribute("Done") == true) do
		task.wait(0.1)
	end
	for _, sound in sounds do
		sound:Stop(0.05)
	end
end

local function stage(node: Instance)
	local c = C.Stage
	if not node:IsA("BasePart") then
		return
	end
	local lamps: { Lamp } = {}
	for _, inst in CollectionService:GetTagged(LAMP_TAG) do
		local center = if inst:IsDescendantOf(workspace) then centerOf(inst) else nil
		if center and (center - node.Position).Magnitude <= c.LampRange then
			table.insert(lamps, lampOf(inst))
		end
	end
	-- Sau bàn chủ toạ, ngay trước mặt người thu micro; bàn che nửa dưới nên không cần xét ghế
	local spot = node.CFrame:PointToWorldSpace(c.Spot)
	local floor = workspace:Raycast(spot, Vector3.new(0, -10, 0), rayParams())
	local function all(scale: number)
		for _, lamp in lamps do
			setLamp(lamp, scale)
		end
	end
	all(0)
	task.wait(c.DarkSeconds)
	local hide = if floor then controllers.ScareFx.Silhouette(floor.Position) else nil
	all(1)
	-- Đèn rọi cục bộ: làm sáng phông sau lưng để nổi bóng người
	local from = node.CFrame:PointToWorldSpace(c.LightFrom)
	local holder = localPart("StageLight", Vector3.new(0.2, 0.2, 0.2), CFrame.lookAt(from, spot))
	holder.Transparency = 1
	spotLight(holder, c)
	if hide then
		controllers.Audio.PlayStinger(STINGER)
	end
	task.wait(c.ShowSeconds)
	holder:Destroy()
	all(0)
	if hide then
		hide()
	end
	task.wait(c.DarkSeconds)
	all(1)
end

-- Behind: ma đứng sau lưng ---------------------------------------------------------------

local function interacting(): boolean
	local id = player:GetAttribute("InteractId")
	return type(id) == "string" and id ~= ""
end

local function interrupted(): boolean
	local chased = player:GetAttribute("ChasedBy")
	return player:GetAttribute("State") ~= "Alive" or (type(chased) == "string" and chased ~= "")
end

local function behind(_node: Instance)
	local c = C.Behind
	local started = os.clock()
	while interacting() and os.clock() - started < c.CloseWaitSeconds do
		task.wait(0.05)
	end
	task.wait(c.DelaySeconds)
	local root = rootPart()
	if root == nil or interrupted() or interacting() then
		return
	end
	local back = -lookFlat()
	local feet: Vector3? = nil
	for _, distance in c.Distances do
		for _, angle in c.Angles do
			feet = feet or standAt(root.Position + CFrame.Angles(0, math.rad(angle), 0):VectorToWorldSpace(back) * distance)
		end
	end
	local ghost = feet and controllers.ScareFx.Ghost(feet)
	if feet == nil or ghost == nil then
		return
	end
	local deadline = os.clock() + c.WaitSeconds
	while lookFlat():Dot(flat(feet - workspace.CurrentCamera.CFrame.Position)) < c.LookDot do
		task.wait()
		if os.clock() > deadline or interrupted() or interacting() then
			ghost.hide(0) -- không quay lại: ma mất mà người chơi không biết
			return
		end
	end
	controllers.Audio.PlayAt(WHISPER, feet + Vector3.new(0, 4, 0))
	task.wait(c.ShowSeconds)
	ghost.hide(c.FadeSeconds)
end

-- Relight: bấm công tắc xong, đèn tự sáng lại một nhịp -------------------------------------

-- Đèn đang bật quanh người chơi, nhìn thấy được (không lấy đèn phòng bên)
local function lampsAround(range: number): { Lamp }
	local eye = workspace.CurrentCamera.CFrame.Position
	local params = rayParams()
	local found: { Lamp } = {}
	local used: { [Instance]: boolean } = {}
	for _, part in workspace:GetPartBoundsInRadius(eye, range) do
		for _, light in part:GetChildren() do
			if light:IsA("Light") and light.Enabled and light.Brightness > 0 and not used[part] then
				local hit = workspace:Raycast(eye, part.Position - eye, params)
				if hit == nil or (hit.Position - part.Position).Magnitude < 1.5 then
					used[part] = true
					-- phần Neon là part anh em trong cùng bộ đèn
					local model = part.Parent
					table.insert(found, lampOf(if model and model:IsA("Model") and #model:GetChildren() <= 8 then model else part))
				end
			end
		end
	end
	return found
end

local function relight(node: Instance)
	local c = C.Relight
	task.wait(c.DelaySeconds)
	local id = node:GetAttribute("NodeId")
	local lamps: { Lamp } = {}
	for _, inst in CollectionService:GetTagged(TASK_LAMP_TAG) do
		if inst:IsDescendantOf(workspace) and inst:GetAttribute("TatKhiXongNode") == id then
			table.insert(lamps, lampOf(inst))
		end
	end
	-- Công tắc quạt, cầu dao: không có đèn riêng, đèn quanh đó đang sáng thì cho tắt phụt trước
	local ownLamps = #lamps > 0
	if not ownLamps then
		lamps = lampsAround(c.LampRange)
	end
	local root = rootPart()
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	if root == nil or #lamps == 0 or interrupted() or (nightState and nightState:GetAttribute("PowerOut") == true) then
		return
	end
	local function setAll(scale: number)
		for _, lamp in lamps do
			setLamp(lamp, scale)
		end
	end
	if not ownLamps then
		setAll(0)
		controllers.Audio.PlayAt(SWITCH_SOUND, lamps[1].position)
		task.wait(c.DarkSeconds)
	end
	-- Chờ trong tối tới khi trong khung hình có chỗ trống (công tắc ở sát tường: lúc người chơi quay ra). Bàn ghế che
	-- chân cũng được
	local feet: Vector3? = nil
	local waitUntil = os.clock() + c.TurnWaitSeconds
	while feet == nil and os.clock() < waitUntil and not interrupted() do
		for _, angle in c.Angles do
			for _, distance in c.Distances do
				local spot = if feet then nil
					else standAt(root.Position + CFrame.Angles(0, math.rad(angle), 0):VectorToWorldSpace(lookFlat()) * distance, 3.5)
				-- standAt bỏ qua vật không va chạm (cánh cửa đang mở) nên phải xét lại bằng mắt
				if spot and controllers.ScareFx.InView(spot + Vector3.new(0, 5, 0), true)
					and controllers.ScareFx.InView(spot + Vector3.new(0, 4, 0), true) then
					feet = spot
				end
			end
		end
		if feet == nil then
			task.wait(0.1)
		end
	end
	local ghost = if feet == nil or interrupted() then nil else controllers.ScareFx.Ghost(feet)
	if feet == nil or ghost == nil then
		setAll(1)
		return
	end
	-- TaskLightService đã đưa Brightness đèn của công tắc về 0 và tối phần Neon; ở đây chỉ bật tạm trên máy này rồi trả lại
	for _, lamp in lamps do
		for light in lamp.lights do
			light.Brightness = c.Brightness
		end
		for face, color in lamp.faces do
			face.Color = if ownLamps then c.FaceColor else color
		end
		controllers.Audio.PlayAt(SWITCH_SOUND, lamp.position)
	end
	controllers.Audio.PlayAt(WHISPER, feet + Vector3.new(0, 4, 0))
	local deadline = os.clock() + c.WaitSeconds
	while os.clock() < deadline and not interrupted()
		and lookFlat():Dot(flat(feet - workspace.CurrentCamera.CFrame.Position)) < c.LookDot do
		task.wait()
	end
	task.wait(c.ShowSeconds)
	ghost.hide(0)
	if not ownLamps then
		setAll(0)
		task.wait(c.BlinkSeconds)
	end
	setAll(1) -- về đúng số lúc đầu (đèn của công tắc: vừa tắt, 0)
end

local SCENES: { [string]: (node: Instance) -> () } = {
	Shelf = shelf :: any,
	Knock = knock,
	Taps = taps,
	Bike = bike,
	Flood = flood,
	Speakers = speakers,
	Stage = stage,
	Behind = behind,
	Relight = relight,
}

function TaskScareFx.Init(c: { [string]: any })
	controllers = c
end

function TaskScareFx.Start()
	Net.OnClient("Fx", function(kind: any, scene: any, node: any)
		local play = if kind == "TaskScare" then SCENES[scene] else nil
		if play and typeof(node) == "Instance" then -- node chưa tải về (StreamingEnabled) thì là nil
			task.spawn(play, node)
		end
	end)
end

return TaskScareFx
