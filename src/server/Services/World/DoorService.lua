--!strict
-- Giữ luật của cửa. Mỗi cánh là một cửa riêng: có trạng thái riêng, giữ E riêng, luôn mở về một phía cố định.
-- Model mang tag Door chỉ là nhóm các cánh, dùng cho khóa, quái phá cửa và hợp đồng với cụm khác.
--
-- Quy ước dữ liệu (World Contract), Builder đặt trong Studio:
--   Model tag Door, Kieu = "Mo" (bản lề) hoặc "Keo" (cửa kéo); cánh là con cháu tên "Canh..."
--   Mo:  mỗi cánh để ĐÓNG trong Studio, có Attachment "BanLe" ở mép bản lề.
--        HuongMo: chiều xoay khi MỞ, nhìn từ trên xuống. 1 = cùng chiều kim đồng hồ, -1 = ngược chiều.
--                 Đóng thì xoay ngược lại về đúng tư thế trong Studio.
--        GocMo:   góc mở hẳn (độ), mặc định Config.Door.SwingDegrees.
--        Hai Attribute trên đặt trên cánh; cánh thiếu thì lấy của Model cửa, rồi mới tới mặc định.
--        DaMo = true thì cánh mở sẵn lúc vào game.
--   Keo: HuongKeo (Vector3), DoDaiKeo (stud), TrangThai = "Mo" | "Dong" là vị trí hiện tại trong Studio
--   Locked = cửa đang khóa, người chơi không mở được; mở bằng chìa (DoorService.Unlock)
--
-- Cửa của task (node TaskNode có MoDauDem = true và VatPath trỏ tới Model tag Door, vd Đóng khối 01 Đông):
--   TaskService ghi Active / Done lên node được bốc (xem TaskService). Ở đây theo dõi node đó:
--     - Đêm nay bốc trúng (Active = true, Done = false): mở mọi cánh và khóa, chờ người làm task đóng.
--     - Làm xong bước (Done = true): đóng mọi cánh và khóa.
--     - Không bốc trúng (Active = nil): mở khóa, cánh giữ như trong Studio, người chơi đóng mở bình thường.
--   Bước bẻ khoá (Lockpick trong TaskDefs, vd Dọn dẹp dãy nhà; Thành 02/12) thì ngược lại:
--     - Bốc trúng, chưa xong: ĐÓNG mọi cánh và khoá; người chơi chơi mini game bẻ khoá (MG8) ở node.
--     - Xong: mở khoá và mở mọi cánh.
--
-- Lệnh debug (đứng gần cánh cửa):
--   /debug door            -- in trạng thái cửa và từng cánh gần nhất
--   /debug doortoggle      -- đóng/mở cánh gần nhất, bỏ qua khóa
--   /debug breach [giây]   -- giả quái phá cửa gần nhất, in thời gian thật
--   /debug unlock          -- mở khóa cửa gần nhất
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local TaskDefs = require(ReplicatedStorage.Shared.Defs.TaskDefs)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

type DoorData = {
	model: Model,
	leaves: { Leaf },
	busy: boolean, -- đang bị quái phá
	lockConn: RBXScriptConnection?, -- nghe Attribute Locked đổi
}
type Leaf = {
	node: PVInstance, -- Model "Canh..." hoặc Part cánh
	door: DoorData,
	closed: CFrame, -- pivot của cánh lúc đóng
	hinge: Vector3?, -- cửa bản lề: điểm trên trục xoay
	angle: number, -- cửa bản lề: góc mở hẳn (radian, theo quy ước CFrame.Angles), đã có dấu
	slide: Vector3?, -- cửa kéo: độ dời khi mở hẳn
	center: Vector3, -- tâm cánh lúc đóng
	open: boolean,
	alpha: NumberValue, -- tiến độ animation: 0 = đóng hẳn, 1 = mở hẳn
}

local DoorService = {}

DoorService.Changed = Signal.new() :: Signal.Signal<Instance, Types.DoorState> -- door, state

local LEAF_TAG = "DoorLeaf" -- server gắn cho từng cánh, InteractionService đăng ký theo tag này
local PASS_THROUGH_NAME = "DoorPassThrough"
local DEBUG_RANGE = 15

local services: { [string]: any } = {}
local doors: { [Instance]: DoorData } = {} -- Model tag Door → dữ liệu cửa
local leaves: { [Instance]: Leaf } = {} -- cánh → dữ liệu cánh
local keyNodeWatched: { [Instance]: boolean } = {}

-- Hình học

local function centerOf(node: PVInstance): Vector3
	if node:IsA("BasePart") then
		return node.Position
	elseif node:IsA("Model") then
		local cf = node:GetBoundingBox()
		return cf.Position
	end
	return node:GetPivot().Position
end

-- Xoay cf quanh trục đứng đi qua điểm `pivot`. Góc dương = ngược chiều kim đồng hồ khi nhìn từ trên xuống.
local function rotateAbout(cf: CFrame, pivot: Vector3, angle: number): CFrame
	return CFrame.new(pivot) * CFrame.Angles(0, angle, 0) * CFrame.new(-pivot) * cf
end

local function isLeafName(name: string): boolean
	return string.match(name, "^Canh") ~= nil
end

-- Cánh = con cháu tên "Canh..." (Model hoặc Part) không nằm trong một cánh khác
local function findLeaves(model: Model): { PVInstance }
	local list: { PVInstance } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("PVInstance") and (d:IsA("Model") or d:IsA("BasePart")) and isLeafName(d.Name) then
			local parent = d.Parent
			local nested = false
			while parent and parent ~= model do
				if isLeafName(parent.Name) then
					nested = true
					break
				end
				parent = parent.Parent
			end
			if not nested then
				table.insert(list, d)
			end
		end
	end
	return list
end

local function rootPosition(p: Player): Vector3?
	local char = p.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

-- Attribute của cánh, cánh không có thì lấy của Model cửa
local function leafAttribute(node: Instance, model: Instance, name: string): any
	local value = node:GetAttribute(name)
	if value == nil then
		value = model:GetAttribute(name)
	end
	return value
end

-- Trạng thái

local function isLocked(model: Instance): boolean
	return model:GetAttribute("Locked") == true
end

local function anyOpen(door: DoorData): boolean
	for _, leaf in door.leaves do
		if leaf.open then
			return true
		end
	end
	return false
end

local function stateOf(door: DoorData): Types.DoorState
	if anyOpen(door) then
		return "Open"
	elseif isLocked(door.model) then
		return "Locked"
	end
	return "Closed"
end

-- Tư thế của cánh ở tiến độ alpha (0 = đóng hẳn, 1 = mở hẳn)
local function poseOf(leaf: Leaf, alpha: number): CFrame
	local slide = leaf.slide
	if slide then
		return CFrame.new(slide * alpha) * leaf.closed
	end
	local hinge = leaf.hinge
	if hinge == nil then
		return leaf.closed
	end
	return rotateAbout(leaf.closed, hinge, leaf.angle * alpha)
end

local function refreshDoor(door: DoorData)
	door.model:SetAttribute("Open", anyOpen(door))
	DoorService.Changed:Fire(door.model, stateOf(door))
end

local refreshPassThrough: (leaf: Leaf) -> ()

-- Đóng hoặc mở một cánh
local function setLeafOpen(leaf: Leaf, open: boolean, seconds: number?)
	if leaf.open == open then
		return
	end
	leaf.open = open
	leaf.node:SetAttribute("Open", open)
	local info = TweenInfo.new(seconds or Config.Door.AnimSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(leaf.alpha, info, { Value = if open then 1 else 0 }):Play()
	refreshPassThrough(leaf)
	refreshDoor(leaf.door)
end

-- Cửa thường: quái tính đường xuyên qua cánh ĐÓNG (C6.3) rồi phá cửa. Cánh đang MỞ thì bỏ PassThrough:
-- cánh mở xoay ra chắn lối, Pathfinding phải coi là vật cản để quái đi vòng, không ủi vào cánh mà kẹt.
-- Cửa khóa: cánh là vật cản, quái đi vòng.
local function setLeafPassThrough(leaf: Leaf, on: boolean)
	local parts: { Instance } = leaf.node:GetDescendants()
	table.insert(parts, leaf.node)
	for _, part in parts do
		if part:IsA("BasePart") then
			local existing = part:FindFirstChild(PASS_THROUGH_NAME)
			if on and existing == nil then
				local modifier = Instance.new("PathfindingModifier")
				modifier.Name = PASS_THROUGH_NAME
				modifier.Label = "Door"
				modifier.PassThrough = true
				modifier.Parent = part
			elseif not on and existing then
				existing:Destroy()
			end
		end
	end
end

-- Quái được tính đường xuyên cánh này không: cánh đóng và cửa không khóa
function refreshPassThrough(leaf: Leaf)
	setLeafPassThrough(leaf, not leaf.open and not isLocked(leaf.door.model))
end

local function setPassThrough(door: DoorData)
	for _, leaf in door.leaves do
		refreshPassThrough(leaf)
	end
end

-- Cửa khóa: các cánh không hiện "E" và quái không tính đường xuyên qua.
-- Gọi lúc dựng và mỗi khi Attribute Locked đổi (chìa, lệnh debug, script khác).
local function applyLock(door: DoorData)
	local locked = isLocked(door.model)
	for _, leaf in door.leaves do
		services.InteractionService.SetEnabled(leaf.node, not locked)
	end
	setPassThrough(door)
end

-- Dựng dữ liệu

local function makeLeaf(door: DoorData, node: PVInstance, kind: string): Leaf?
	local model = door.model
	local leaf: Leaf = {
		node = node,
		door = door,
		closed = node:GetPivot(),
		hinge = nil,
		angle = 0,
		slide = nil,
		center = centerOf(node),
		open = false,
		alpha = Instance.new("NumberValue"),
	}

	if kind == "Mo" then
		local hinge = node:FindFirstChild("BanLe", true)
		if hinge == nil or not hinge:IsA("Attachment") then
			warn(`[DoorService] {node:GetFullName()} thiếu Attachment BanLe, bỏ qua cánh này`)
			return nil
		end
		leaf.hinge = hinge.WorldPosition

		local huong = leafAttribute(node, model, "HuongMo")
		if huong ~= 1 and huong ~= -1 then
			warn(`[DoorService] {node:GetFullName()} HuongMo phải là 1 hoặc -1, tạm dùng 1`)
			huong = 1
		end
		local degrees = leafAttribute(node, model, "GocMo")
		if typeof(degrees) ~= "number" or degrees <= 0 or degrees > 180 then
			if degrees ~= nil then
				warn(`[DoorService] {node:GetFullName()} GocMo phải từ 1 tới 180 độ, tạm dùng mặc định`)
			end
			degrees = Config.Door.SwingDegrees
		end
		-- HuongMo = 1 là cùng chiều kim đồng hồ, tức góc âm theo quy ước CFrame.Angles
		leaf.angle = -huong * math.rad(degrees)
	else
		local dir = leafAttribute(node, model, "HuongKeo")
		local length = leafAttribute(node, model, "DoDaiKeo")
		if typeof(dir) ~= "Vector3" or typeof(length) ~= "number" or dir.Magnitude < 0.01 then
			warn(`[DoorService] {model:GetFullName()} là cửa kéo nhưng thiếu HuongKeo hoặc DoDaiKeo`)
			return nil
		end
		local offset = dir.Unit * length
		leaf.slide = offset
		if model:GetAttribute("TrangThai") == "Mo" then
			-- Trong Studio cánh đang ở vị trí mở: lùi lại để ra tư thế đóng
			leaf.closed = CFrame.new(-offset) * leaf.closed
			leaf.center -= offset
			leaf.open = true
			leaf.alpha.Value = 1
		end
	end

	leaf.alpha.Changed:Connect(function(value: number)
		node:PivotTo(poseOf(leaf, value))
	end)
	node:SetAttribute("Open", leaf.open)
	return leaf
end

local function setup(instance: Instance)
	if doors[instance] then
		return
	end
	if not instance:IsA("Model") then
		warn(`[DoorService] Door phải là Model: {instance:GetFullName()}`)
		return
	end
	local kind = instance:GetAttribute("Kieu")
	if kind ~= "Mo" and kind ~= "Keo" then
		warn(`[DoorService] {instance:GetFullName()} có Kieu "{kind}" không hỗ trợ (cần "Mo" hoặc "Keo")`)
		return
	end

		local door: DoorData = { model = instance, leaves = {}, busy = false, lockConn = nil }
	for _, node in findLeaves(instance) do
		local leaf = makeLeaf(door, node, kind)
		if leaf then
			table.insert(door.leaves, leaf)
		end
	end
	if #door.leaves == 0 then
		warn(`[DoorService] {instance:GetFullName()} không có cánh nào dùng được`)
		return
	end

	doors[instance] = door
	for _, leaf in door.leaves do
		leaves[leaf.node] = leaf
		CollectionService:AddTag(leaf.node, LEAF_TAG)
	end
	applyLock(door)
	door.lockConn = instance:GetAttributeChangedSignal("Locked"):Connect(function()
		applyLock(door)
		DoorService.Changed:Fire(door.model, stateOf(door))
	end)

	-- Cửa bản lề DaMo: Builder để cánh đóng trong Studio, game mở sẵn theo HuongMo của từng cánh
	if kind == "Mo" and instance:GetAttribute("DaMo") == true then
		for _, leaf in door.leaves do
			leaf.open = true
			leaf.node:SetAttribute("Open", true)
			leaf.alpha.Value = 1
		end
	end
	instance:SetAttribute("Open", anyOpen(door))
end

local function teardown(instance: Instance)
	local door = doors[instance]
	if door == nil then
		return
	end
	doors[instance] = nil
	if door.lockConn then
		door.lockConn:Disconnect()
	end
	for _, leaf in door.leaves do
		leaves[leaf.node] = nil
		CollectionService:RemoveTag(leaf.node, LEAF_TAG)
		services.InteractionService.SetEnabled(leaf.node, true) -- không để sót dấu tắt
	end
end

-- Nhận cả Model cửa lẫn một cánh
local function doorData(instance: Instance): DoorData?
	local door = doors[instance]
	if door then
		return door
	end
	local leaf = leaves[instance]
	return if leaf then leaf.door else nil
end

-- Lệnh debug

local function nearestLeaf(p: Player): Leaf
	local pos = rootPosition(p)
	if pos == nil then
		error("Chưa có nhân vật")
	end
	local best: Leaf? = nil
	local bestDistance = DEBUG_RANGE
	for _, leaf in leaves do
		local distance = (leaf.center - pos).Magnitude
		if distance < bestDistance then
			best, bestDistance = leaf, distance
		end
	end
	if best == nil then
		error(`Không có cánh cửa nào trong {DEBUG_RANGE} stud`)
	end
	return best
end

-- Cửa của task -------------------------------------------------------------

local TASK_NODE_TAG = "TaskNode"
local taskNodeWatched: { [Instance]: boolean } = {}

-- Model tag Door mà node task chỉ tới (VatPath tính từ Workspace/CaTrucCuoi), nil nếu không phải cửa
local function taskDoorOf(node: Instance): DoorData?
	local path = node:GetAttribute("VatPath")
	local root = workspace:FindFirstChild("CaTrucCuoi")
	if typeof(path) ~= "string" or root == nil then
		return nil
	end
	local current: Instance? = root
	for name in string.gmatch(path, "[^%.]+") do
		current = if current then current:FindFirstChild(name) else nil
	end
	return if current then doors[current] else nil
end

-- Cửa khoá khi xong bước (node có KhoaCuaKhiXong = true; trước 02/12 là Khoá cửa chính Hội trường TatLoa_12_B5_1,
-- nay bước đó đổi thành bẻ khoá ở đầu task, doorsNear dùng chung cho bẻ khoá cửa 2 cánh):
--   Làm xong (Active và Done): cánh nào đang mở thì đóng lại, rồi khoá; người chơi và quái không mở được nữa.
--   Cửa đang đóng thì chỉ khoá.
--   Task lùi bước (Done về false): mở khoá cửa đã khoá theo task, cánh giữ nguyên.
-- VatPath trỏ tới tên cửa. Mọi Model tag Door cùng tên, cùng thư mục, trong LOCK_NEAR stud quanh node đều khoá
-- (cửa 2 cánh tách thành 2 Model cùng tên, như CuaChinh của Hội trường).
local LOCK_NEAR = 10
local lockNodeWatched: { [Instance]: boolean } = {}

local function doorsNear(node: Instance): { DoorData }
	local list: { DoorData } = {}
	local path = node:GetAttribute("VatPath")
	local root = workspace:FindFirstChild("CaTrucCuoi")
	if typeof(path) ~= "string" or root == nil or not node:IsA("BasePart") then
		return list
	end
	local names = string.split(path, ".")
	local parent: Instance? = root
	for i = 1, #names - 1 do
		parent = if parent then parent:FindFirstChild(names[i]) else nil
	end
	if parent == nil then
		return list
	end
	for _, child in parent:GetChildren() do
		local door = doors[child]
		if child.Name == names[#names] and door then
			local center = door.model:GetBoundingBox().Position
			if (center - node.Position).Magnitude <= LOCK_NEAR then
				table.insert(list, door)
			end
		end
	end
	return list
end

-- Node thuộc bước bẻ khoá (TaskDefs: Steps[Step].Lockpick)
local function isLockpickNode(node: Instance): boolean
	local template = TaskDefs.Tasks[node:GetAttribute("MauTask") :: any]
	local step = node:GetAttribute("Step")
	local def = if template and typeof(step) == "number" then template.Steps[step] else nil
	return def ~= nil and (def.Lockpick == true or def.OpensDoor == true)
end

local function syncTaskDoor(node: Instance)
	local door = taskDoorOf(node)
	if door == nil then
		return
	end
	if node:GetAttribute("Active") == true and isLockpickNode(node) then
		local done = node:GetAttribute("Done") == true
		-- cửa 2 cánh tách thành 2 Model cùng tên (CuaChinh Hội trường, bẻ khoá bước 1 của Tắt loa; Thành 02/12): khoá cả hai
		local list = doorsNear(node)
		if #list == 0 then
			list = { door }
		end
		for _, each in list do
			each.model:SetAttribute("Locked", not done)
			for _, leaf in each.leaves do
				setLeafOpen(leaf, done)
			end
		end
		return
	end
	if node:GetAttribute("Active") == true then
		local done = node:GetAttribute("Done") == true
		door.model:SetAttribute("Locked", true)
		for _, leaf in door.leaves do
			setLeafOpen(leaf, not done)
		end
	else
		door.model:SetAttribute("Locked", false)
	end
end

local function watchTaskNode(node: Instance)
	if taskNodeWatched[node] or node:GetAttribute("MoDauDem") ~= true then
		return
	end
	taskNodeWatched[node] = true
	node:GetAttributeChangedSignal("Active"):Connect(function()
		syncTaskDoor(node)
	end)
	node:GetAttributeChangedSignal("Done"):Connect(function()
		syncTaskDoor(node)
	end)
	syncTaskDoor(node)
end

local function syncKeyDoor(node: Instance)
	if node:GetAttribute("Active") ~= true or node:GetAttribute("Done") ~= true then
		return
	end
	local door = taskDoorOf(node)
	local key = node:GetAttribute("KeyId")
	if door == nil or typeof(key) ~= "string" or door.model:GetAttribute("KeyId") ~= key then
		return
	end
	if not isLocked(door.model) then
		return
	end
	if DoorService.Unlock(door.model) then
		for _, leaf in door.leaves do
			setLeafOpen(leaf, true)
		end
		print(`[DoorService] {node.Name} xong: mở khoá {door.model:GetFullName()}`)
	end
end

local function syncLockNode(node: Instance)
	local doneNow = node:GetAttribute("Active") == true and node:GetAttribute("Done") == true
	for _, door in doorsNear(node) do
		if doneNow then
			for _, leaf in door.leaves do
				setLeafOpen(leaf, false) -- cánh đang đóng thì không làm gì
			end
			door.model:SetAttribute("KhoaBoiTask", true)
			door.model:SetAttribute("Locked", true)
		elseif door.model:GetAttribute("KhoaBoiTask") == true then
			door.model:SetAttribute("KhoaBoiTask", nil)
			door.model:SetAttribute("Locked", false)
		end
	end
	if doneNow then
		print(`[DoorService] {node.Name} xong: đóng và khoá {#doorsNear(node)} cửa`)
	end
end

local function watchLockNode(node: Instance)
	if lockNodeWatched[node] or node:GetAttribute("KhoaCuaKhiXong") ~= true then
		return
	end
	lockNodeWatched[node] = true
	node:GetAttributeChangedSignal("Active"):Connect(function()
		syncLockNode(node)
	end)
	node:GetAttributeChangedSignal("Done"):Connect(function()
		syncLockNode(node)
	end)
	if #doorsNear(node) == 0 then
		warn(`[DoorService] {node.Name} có KhoaCuaKhiXong nhưng không tìm thấy cửa (VatPath, trong {LOCK_NEAR} stud)`)
	end
end

local function watchKeyNode(node: Instance)
	watchLockNode(node)
	if keyNodeWatched[node] or node:GetAttribute("MoDauDem") == true then
		return -- cửa kiểu "đóng cửa" đã có watchTaskNode lo
	end
	local key = node:GetAttribute("KeyId")
	if typeof(key) ~= "string" or key == "" or taskDoorOf(node) == nil then
		return
	end
	keyNodeWatched[node] = true
	node:GetAttributeChangedSignal("Done"):Connect(function()
		syncKeyDoor(node)
	end)
end

local function registerDebug()
	local DebugService = services.DebugService
	DebugService.Register("door", function(p: Player)
		local door = nearestLeaf(p).door
		local m = door.model
		local states: { string } = {}
		for i, leaf in door.leaves do
			local detail = if leaf.hinge then `, mở {string.format("%.0f", math.deg(math.abs(leaf.angle)))}° {if leaf.angle < 0 then "cùng" else "ngược"} chiều kim đồng hồ` else ""
			table.insert(states, `cánh {i} {if leaf.open then "mở" else "đóng"}{detail}`)
		end
		print(`[DoorService] {m:GetFullName()}: {stateOf(door)} ({table.concat(states, "; ")}), Kieu={m:GetAttribute("Kieu")}, Locked={isLocked(m)}`)
	end)
	DebugService.Register("doortoggle", function(p: Player)
		local leaf = nearestLeaf(p)
		setLeafOpen(leaf, not leaf.open)
	end)
	DebugService.Register("breach", function(p: Player, secondsText: string?)
		local door = nearestLeaf(p).door
		local started = os.clock()
		task.spawn(function()
			local ok = DoorService.Breach(door.model, tonumber(secondsText))
			print(`[DoorService] Breach {door.model.Name}: {ok} sau {string.format("%.2f", os.clock() - started)} giây`)
		end)
	end)
	DebugService.Register("unlock", function(p: Player)
		local door = nearestLeaf(p).door
		print(`[DoorService] Unlock {door.model.Name}: {DoorService.Unlock(door.model)}`)
	end)
end

function DoorService.Init(s: { [string]: any })
	services = s
end

function DoorService.Start()
	for _, instance in CollectionService:GetTagged("Door") do
		setup(instance)
	end
	CollectionService:GetInstanceAddedSignal("Door"):Connect(setup)
	CollectionService:GetInstanceRemovedSignal("Door"):Connect(teardown)

	services.InteractionService.Register(LEAF_TAG, {
		HoldSeconds = Config.Door.HoldSeconds,
		Text = "Open / close door",
		DoneSound = false,
		Compact = true, -- chỉ "E" ở tâm màn hình + thanh tiến độ ngang
		CanUse = function(_p: Player, target: Instance): boolean
			local leaf = leaves[target]
			return leaf ~= nil and not leaf.door.busy and not isLocked(leaf.door.model)
		end,
		OnComplete = function(p: Player, target: Instance)
			local leaf = leaves[target]
			if leaf == nil or leaf.door.busy or isLocked(leaf.door.model) then
				return
			end
			local opening = not leaf.open
			setLeafOpen(leaf, opening)
			if opening then
				services.NoiseService.Emit(leaf.center, Config.Noise.Door, "door", p)
			end
		end,
	})

	registerDebug()

	-- Cửa của task: sau khi mọi cửa đã nạp
	for _, node in CollectionService:GetTagged(TASK_NODE_TAG) do
		watchTaskNode(node)
		watchKeyNode(node)
	end
	CollectionService:GetInstanceAddedSignal(TASK_NODE_TAG):Connect(function(node)
		watchTaskNode(node)
		watchKeyNode(node)
	end)

	local doorCount, leafCount = 0, 0
	for _ in doors do
		doorCount += 1
	end
	for _ in leaves do
		leafCount += 1
	end
	print(`[DoorService] Đã nạp {doorCount}/{#CollectionService:GetTagged("Door")} cửa, {leafCount} cánh`)
end

-- API công khai (docs/contracts.md). `door` nhận Model tag Door hoặc một cánh của nó.

-- Model cửa chứa `instance` (ví dụ part quái raycast trúng), nil nếu không thuộc cửa nào
function DoorService.DoorOf(instance: Instance): Instance?
	local current: Instance? = instance
	while current do
		local door = doorData(current)
		if door then
			return door.model
		end
		current = current.Parent
	end
	return nil
end

function DoorService.Close(door: Instance)
	local d = doorData(door)
	if d then
		for _, leaf in d.leaves do
			setLeafOpen(leaf, false)
		end
	end
end

-- true khi mọi cánh đều đóng
function DoorService.IsClosed(door: Instance): boolean
	local d = doorData(door)
	return d == nil or not anyOpen(d)
end

-- Quái phá cửa: chờ `sec` giây (mặc định Config.Monster.BreachSeconds) rồi mở mọi cánh.
-- Hàm yield. Trả true nếu đi qua được (cửa đã có cánh mở, hoặc phá xong); false nếu cửa khóa.
function DoorService.Breach(door: Instance, sec: number?): boolean
	local d = doorData(door)
	if d == nil then
		return false
	end
	if anyOpen(d) then
		return true
	end
	if isLocked(d.model) then
		return false
	end
	if d.busy then -- con khác đang phá: chờ cùng
		while d.busy do
			task.wait()
		end
		return anyOpen(d)
	end
	d.busy = true
	task.wait(sec or Config.Monster.BreachSeconds)
	d.busy = false
	if d.model.Parent == nil then
		return false
	end
	for _, leaf in d.leaves do
		setLeafOpen(leaf, true, Config.Door.BreachAnimSeconds)
	end
	return true
end

-- Mở khóa bằng chìa. Trả false nếu không phải cửa đã đăng ký, hoặc cửa khóa cứng (KhoaCung).
function DoorService.Unlock(door: Instance): boolean
	local d = doorData(door)
	if d == nil then
		return false
	end
	if d.model:GetAttribute("KhoaCung") == true then
		return false -- khóa cứng: không chìa nào mở được
	end
	if isLocked(d.model) then
		d.model:SetAttribute("Locked", false) -- listener trong setup bật lại "E", pass-through, phát Changed
	end
	return true
end

return DoorService