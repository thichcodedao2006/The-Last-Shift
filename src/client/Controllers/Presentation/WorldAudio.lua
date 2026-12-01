--!strict
-- Âm thế giới, chạy trên client của từng người (phát qua Controllers/Presentation/Audio):
--   - Âm nền 2D: camera trong khối tag Building thì phát AudioDefs.Ambience.Indoor, ở ngoài thì Outdoor,
--     chuyển dần trong AMBIENCE_FADE giây. Ambience.Always phát suốt (Drone_KinhDi).
--   - Âm đồ vật 3D lặp: Model/BasePart có tên trong AudioDefs.Objects, hoặc có Attribute AmThanh = "<id>"
--     (AmThanh = "" để vật đó im). Map có hàng trăm đèn nên chỉ MAX_ACTIVE vật gần camera nhất,
--     tối đa MAX_PER_SOUND vật cho mỗi loại âm, trong MaxDistance của âm mới kêu.
--     Vật có Light bên trong chỉ kêu khi đèn sáng (mất điện thì im); tắt ngắn hơn LIGHT_GRACE giây
--     (chập chờn) thì vẫn kêu.
--   - Cửa: cánh (tag DoorLeaf do DoorService gắn) đổi Attribute Open thì phát âm một lần tại cánh,
--     theo AudioDefs.Doors[Kieu]. Ghi đè bằng Attribute AmCua trên cánh hoặc Model cửa ("" = im).
-- Streaming: vật và cánh cửa stream vào thì tự gắn, stream ra thì tự dọn.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AudioDefs = require(ReplicatedStorage.Shared.Defs.AudioDefs)
local Audio = require(script.Parent.Audio)

local AMBIENCE_FADE = 1.5 -- giây chuyển âm nền giữa trong và ngoài nhà
local AMBIENCE_CHECK = 0.25 -- giây giữa hai lần xét trong/ngoài nhà
local OBJECT_CHECK = 0.5 -- giây giữa hai lần chọn vật đang kêu
local OBJECT_FADE = 0.5 -- giây nhỏ dần khi vật thôi kêu
local MAX_ACTIVE = 6
local MAX_PER_SOUND = 2
local LIGHT_GRACE = 1.5
local DEFAULT_RANGE = 40 -- âm vật không có MaxDistance
local SCAN_BATCH = 4000 -- quét map lúc vào game: nghỉ một frame sau mỗi bấy nhiêu instance

type Layer = { handle: Audio.Handle, level: number, target: number }
type Item = { instance: Instance, id: string, position: Vector3, range: number, lastLit: number }
type Active = { handle: Audio.Handle, anchor: BasePart }

local WorldAudio = {}

local layers: { [string]: Layer } = {}
local buildings: { [Instance]: BasePart } = {}
local items: { [Instance]: Item } = {}
local active: { [Instance]: Active } = {}
local doorLeaves: { [Instance]: RBXScriptConnection } = {}
local warned: { [string]: boolean } = {}

local function warnOnce(key: string, message: string)
	if warned[key] then
		return
	end
	warned[key] = true
	warn(message)
end

-- Âm nền

local function startLayer(id: string, target: number)
	if layers[id] then
		return
	end
	local handle = Audio.Play2D(id)
	if handle == nil then
		return -- chưa có Asset: Audio đã cảnh báo
	end
	handle:SetVolume(0)
	layers[id] = { handle = handle, level = 0, target = target }
end

local function isIndoor(pos: Vector3): boolean
	for _, part in buildings do
		local p = part.CFrame:PointToObjectSpace(pos)
		local half = part.Size / 2
		if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then
			return true
		end
	end
	return false
end

local function setAmbience(indoor: boolean)
	local on = if indoor then AudioDefs.Ambience.Indoor else AudioDefs.Ambience.Outdoor
	local off = if indoor then AudioDefs.Ambience.Outdoor else AudioDefs.Ambience.Indoor
	for _, id in off do
		local layer = layers[id]
		if layer then
			layer.target = 0
		end
	end
	for _, id in on do
		local layer = layers[id]
		if layer then
			layer.target = 1
		end
	end
end

local function fadeLayers(dt: number)
	local step = dt / AMBIENCE_FADE
	for _, layer in layers do
		if layer.level ~= layer.target then
			layer.level = if layer.target > layer.level
				then math.min(layer.target, layer.level + step)
				else math.max(layer.target, layer.level - step)
			layer.handle:SetVolume(layer.level)
		end
	end
end

local function addBuilding(instance: Instance)
	if instance:IsA("BasePart") then
		buildings[instance] = instance
	end
end

-- Đồ vật

local function soundIdOf(instance: Instance): string?
	local own = instance:GetAttribute("AmLap") -- không dùng AmThanh: map đã dùng tên đó (MayPhat, MayBienAp)
	if typeof(own) == "string" then
		return if own ~= "" then own else nil
	end
	return AudioDefs.Objects[instance.Name]
end

local function positionOf(instance: Instance): Vector3?
	if instance:IsA("BasePart") then
		return instance.Position
	elseif instance:IsA("Model") then
		return instance:GetPivot().Position
	end
	return nil
end

local function anchorOf(instance: Instance): BasePart?
	if instance:IsA("BasePart") then
		return instance
	elseif instance:IsA("Model") then
		return instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function addItem(instance: Instance)
	if items[instance] or not (instance:IsA("Model") or instance:IsA("BasePart")) then
		return
	end
	local id = soundIdOf(instance)
	if id == nil then
		return
	end
	local def = AudioDefs.Sounds[id]
	if def == nil then
		warnOnce(`id:{id}`, `[WorldAudio] {instance:GetFullName()} dùng âm "{id}" nhưng AudioDefs.Sounds không có`)
		return
	end
	-- Vật lồng trong vật đã có âm (TiVi chứa Part TiVi): chỉ tính vật ngoài cùng
	local ancestor = instance.Parent
	while ancestor and ancestor ~= workspace do
		if items[ancestor] then
			return
		end
		ancestor = ancestor.Parent
	end
	local position = positionOf(instance)
	if position == nil then
		return
	end
	items[instance] = {
		instance = instance,
		id = id,
		position = position,
		range = def.MaxDistance or DEFAULT_RANGE,
		lastLit = -math.huge,
	}
end

local function stopActive(instance: Instance, fade: number?)
	local entry = active[instance]
	if entry then
		active[instance] = nil
		entry.handle:Stop(fade)
	end
end

local function removeItem(instance: Instance)
	if items[instance] then
		items[instance] = nil
		stopActive(instance)
	end
end

-- Vật không có Light thì luôn kêu; có Light thì kêu khi còn đèn sáng (hoặc vừa tắt chưa quá LIGHT_GRACE)
local function isLit(item: Item, now: number): boolean
	if item.instance:GetAttribute("AmBoQuaDen") == true then
		return true -- vật kêu dù đèn bên trong tắt (HopCauChi Hội trường)
	end
	local hasLight = false
	for _, descendant in item.instance:GetDescendants() do
		if descendant:IsA("Light") then
			hasLight = true
			if (descendant :: Light).Enabled then
				item.lastLit = now
				return true
			end
		end
	end
	return not hasLight or now - item.lastLit < LIGHT_GRACE
end

local function updateObjects()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local origin = camera.CFrame.Position
	local now = os.clock()

	local nearby: { { item: Item, distance: number } } = {}
	for _, item in items do
		local distance = (item.position - origin).Magnitude
		if distance <= item.range and isLit(item, now) and item.instance:GetAttribute("AmTat") ~= true then
			table.insert(nearby, { item = item, distance = distance })
		end
	end
	table.sort(nearby, function(a, b)
		return a.distance < b.distance
	end)

	local chosen: { [Instance]: Item } = {}
	local perSound: { [string]: number } = {}
	local count = 0
	for _, entry in nearby do
		if count >= MAX_ACTIVE then
			break
		end
		local item = entry.item
		local used = perSound[item.id] or 0
		if used < MAX_PER_SOUND then
			perSound[item.id] = used + 1
			chosen[item.instance] = item
			count += 1
		end
	end

	for instance, entry in active do
		if chosen[instance] == nil or not entry.anchor:IsDescendantOf(workspace) then
			stopActive(instance, OBJECT_FADE)
		end
	end
	for instance, item in chosen do
		if active[instance] == nil then
			local anchor = anchorOf(instance)
			if anchor then
				local handle = Audio.Attach(item.id, anchor)
				if handle then
					active[instance] = { handle = handle, anchor = anchor }
				end
			end
		end
	end
end

local function scan()
	local count = 0
	for _, instance in workspace:GetDescendants() do
		addItem(instance)
		count += 1
		if count % SCAN_BATCH == 0 then
			task.wait()
		end
	end
end

-- Cửa

local function doorSoundOf(leaf: Instance): string?
	local own = leaf:GetAttribute("AmCua")
	if typeof(own) == "string" then
		return if own ~= "" then own else nil
	end
	local node = leaf.Parent
	while node and node ~= workspace do
		if CollectionService:HasTag(node, "Door") then
			local override = node:GetAttribute("AmCua")
			if typeof(override) == "string" then
				return if override ~= "" then override else nil
			end
			local kind = node:GetAttribute("Kieu")
			return if typeof(kind) == "string" and AudioDefs.Doors[kind] then AudioDefs.Doors[kind] else AudioDefs.Doors.Mo
		end
		node = node.Parent
	end
	return AudioDefs.Doors.Mo
end

local function addLeaf(leaf: Instance)
	if doorLeaves[leaf] or not leaf:IsA("PVInstance") then
		return
	end
	doorLeaves[leaf] = leaf:GetAttributeChangedSignal("Open"):Connect(function()
		local id = doorSoundOf(leaf)
		if id then
			Audio.PlayAt(id, (leaf :: PVInstance):GetPivot().Position)
		end
	end)
end

local function removeLeaf(leaf: Instance)
	local connection = doorLeaves[leaf]
	if connection then
		doorLeaves[leaf] = nil
		connection:Disconnect()
	end
end

-- Id trong các bảng ghép phải có trong Sounds (gõ sai tên thì báo ngay lúc vào game)
local function checkIds()
	local function check(where: string, id: string)
		if AudioDefs.Sounds[id] == nil then
			warn(`[WorldAudio] AudioDefs.{where} dùng "{id}" nhưng Sounds không có id này`)
		end
	end
	for name, id in AudioDefs.Objects do
		check(`Objects.{name}`, id)
	end
	for kind, id in AudioDefs.Doors do
		check(`Doors.{kind}`, id)
	end
	for group, list in AudioDefs.Ambience do
		for _, id in list do
			check(`Ambience.{group}`, id)
		end
	end
end

function WorldAudio.Start()
	checkIds()

	-- Âm nền
	for _, id in AudioDefs.Ambience.Always do
		startLayer(id, 1)
	end
	for _, id in AudioDefs.Ambience.Indoor do
		startLayer(id, 0)
	end
	for _, id in AudioDefs.Ambience.Outdoor do
		startLayer(id, 0)
	end
	for _, instance in CollectionService:GetTagged("Building") do
		addBuilding(instance)
	end
	CollectionService:GetInstanceAddedSignal("Building"):Connect(addBuilding)
	CollectionService:GetInstanceRemovedSignal("Building"):Connect(function(instance: Instance)
		buildings[instance] = nil
	end)

	-- Cửa
	for _, leaf in CollectionService:GetTagged("DoorLeaf") do
		addLeaf(leaf)
	end
	CollectionService:GetInstanceAddedSignal("DoorLeaf"):Connect(addLeaf)
	CollectionService:GetInstanceRemovedSignal("DoorLeaf"):Connect(removeLeaf)

	-- Nhịp chung: chuyển âm nền mỗi frame, xét trong/ngoài nhà và chọn vật theo chu kỳ
	local ambienceTimer, objectTimer = AMBIENCE_CHECK, 0
	RunService.Heartbeat:Connect(function(dt: number)
		ambienceTimer += dt
		if ambienceTimer >= AMBIENCE_CHECK then
			ambienceTimer = 0
			local camera = workspace.CurrentCamera
			if camera then
				setAmbience(isIndoor(camera.CFrame.Position))
			end
		end
		fadeLayers(dt)
		objectTimer += dt
		if objectTimer >= OBJECT_CHECK then
			objectTimer = 0
			updateObjects()
		end
	end)

	-- Đồ vật: nghe trước rồi mới quét, vật stream vào giữa lúc quét không bị sót
	workspace.DescendantAdded:Connect(addItem)
	workspace.DescendantRemoving:Connect(removeItem)
	scan()
end

return WorldAudio