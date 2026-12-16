--!strict
-- Controllers/Presentation/FanSpin (cụm K7 Trình bày, phía client)
-- Quạt trần quay: mọi Model tên QuatTranDon / QuatTran trong Workspace quay quanh trục đứng qua tâm quạt.
--   - Chỉ xoay trên client (CFrame của các Part trong quạt), không đụng server, không đổi va chạm.
--   - Quạt có Attribute AmTat = true (KeyRackService ghi khi node ImKhiXongNode xong, vd tắt quạt của task
--     Dọn phòng TĐ9 hay Tắt quạt) thì quay chậm dần rồi đứng; AmTat bỏ đi thì quay lại.
--   - Quạt có Attribute QuayTat = true thì luôn đứng yên (quạt hỏng, quạt trang trí).
--   - Chỉ quạt trong RANGE stud quanh camera được cập nhật mỗi frame, tối đa MAX_ACTIVE quạt gần nhất,
--     quạt xa giữ nguyên góc đang có.
-- Trục quay (Thành 16/12): quạt là một khối Union gộp cả chân gắn trần, cần, thân và cánh, tâm khối không trùng trục
-- quạt (quạt 3 cánh lệch tâm), nên trước đây quay quanh tâm khối làm chân gắn và cần đảo vòng tròn. Giờ lấy trục:
--   - Part tên Motor trong quạt (quạt giảng đường MauV2…): trục đi qua Part đó;
--   - Union có trong AXIS_UNIONS (quạt 3 cánh căng tin 33, nhà công vụ 31, TTGDQPAN 32; quạt 4 cánh QuatTranDon):
--     trục lệch theo bảng;
--   - còn lại: tâm quạt.
--   Trục đo bằng cách xoay bản sao quạt 0/90/180/270° và đo vị trí cần quạt trên ảnh chụp ngang, sai số còn
--   khoảng 0,005 stud (17/12).
--   Quay quanh đúng trục thì chân gắn, cần và thân (tròn) đứng yên trong mắt, chỉ thấy cánh và đầu quạt quay.
--   Part chân gắn riêng (STATIC_PARTS, vd JHookPart) không quay.
-- Streaming (map bật StreamingEnabled): Model quạt và từng Part của nó stream vào lúc khác nhau, nên Part nào
-- vào sau thì gắn thêm vào quạt; Part stream ra thì bỏ.
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local FAN_NAMES: { [string]: boolean } = {
	QuatTranDon = true,
	QuatTran = true,
}
-- Union quạt → trục quay, tính theo khung của chính Union
local AXIS_UNIONS: { { name: string, size: Vector3, offset: Vector3 } } = {
	{ name = "QuatTran_Khoi", size = Vector3.new(3.736, 1.687, 4.301), offset = Vector3.new(0.482, 0, 0) },
	{
		name = '52" FanWinds Old Timer Ceiling Fan_Khoi',
		size = Vector3.new(1.303, 4.311, 4.302),
		offset = Vector3.new(0, -0.01, 0.003),
	},
}
local AXIS_PARTS: { [string]: boolean } = { Motor = true }
local STATIC_PARTS: { [string]: boolean } = { JHookPart = true, JHookAttachment = true }
local SPEED = 7 -- rad/giây khi quay đều (khoảng 1,1 vòng/giây)
local SPIN_UP = 3 -- rad/giây² lúc bật lại
local SPIN_DOWN = 2.5 -- rad/giây² lúc tắt: quạt thật quay thêm vài giây mới đứng
local RANGE = 80
local MAX_ACTIVE = 12
local PICK_EVERY = 0.5 -- giây giữa hai lần chọn quạt gần camera
local SCAN_BATCH = 4000

type Fan = {
	model: Model,
	center: Vector3,
	parts: { [BasePart]: CFrame }, -- Part → CFrame gốc (góc 0), tính theo khung đặt ở tâm quạt
	axisFound: boolean, -- đã lấy được trục thật (Motor / Union trong bảng)
	angle: number,
	speed: number,
}

local FanSpin = {}

local fans: { [Model]: Fan } = {}
local near: { Fan } = {}

-- Trục quay quạt suy từ Part này (nil: Part không cho biết trục)
local function axisFrom(part: BasePart): Vector3?
	if AXIS_PARTS[part.Name] then
		return part.Position
	end
	if part:IsA("UnionOperation") then
		for _, item in AXIS_UNIONS do
			if part.Name == item.name and (part.Size - item.size).Magnitude < 0.01 then
				return part.CFrame:PointToWorldSpace(item.offset)
			end
		end
	end
	return nil
end

-- Dời tâm quay, giữ nguyên tư thế góc 0 của các Part đã có
local function recenter(fan: Fan, point: Vector3)
	local center = Vector3.new(point.X, fan.center.Y, point.Z)
	local old = CFrame.new(fan.center)
	local new = CFrame.new(center)
	for part, base in fan.parts do
		fan.parts[part] = new:ToObjectSpace(old * base)
	end
	fan.center = center
end

-- Part mới của quạt: còn ở góc 0 như trong Studio, nên lấy CFrame hiện tại làm gốc
local function addPart(fan: Fan, part: BasePart)
	if STATIC_PARTS[part.Name] or fan.parts[part] ~= nil then
		return
	end
	if not fan.axisFound then
		local axis = axisFrom(part)
		if axis then
			fan.axisFound = true
			recenter(fan, axis)
		end
	end
	fan.parts[part] = CFrame.new(fan.center):ToObjectSpace(part.CFrame)
end

local function addFan(instance: Instance)
	if not instance:IsA("Model") or not FAN_NAMES[instance.Name] or fans[instance] then
		return
	end
	if CollectionService:HasTag(instance, "Door") then
		return
	end
	local fan: Fan = {
		model = instance,
		center = instance:GetPivot().Position, -- WorldPivot có sẵn dù Part chưa stream vào
		parts = {},
		axisFound = false,
		angle = 0,
		speed = 0,
	}
	fans[instance] = fan
	for _, d in instance:GetDescendants() do
		if d:IsA("BasePart") then
			addPart(fan, d)
		end
	end
end

-- Quạt chứa vật này (vật nằm trong Model tên QuatTranDon / QuatTran)
local function fanOf(instance: Instance): Fan?
	local node = instance.Parent
	while node and node ~= workspace do
		local fan = fans[node :: any]
		if fan then
			return fan
		end
		node = node.Parent
	end
	return nil
end

local function onAdded(instance: Instance)
	if FAN_NAMES[instance.Name] then
		addFan(instance)
	elseif instance:IsA("BasePart") then
		local fan = fanOf(instance)
		if fan then
			addPart(fan, instance)
		end
	end
end

local function onRemoving(instance: Instance)
	if instance:IsA("Model") and fans[instance] then
		fans[instance] = nil
	elseif instance:IsA("BasePart") then
		local fan = fanOf(instance)
		if fan then
			fan.parts[instance] = nil
		end
	end
end

local function wantsSpin(fan: Fan): boolean
	local m = fan.model
	return m:GetAttribute("AmTat") ~= true and m:GetAttribute("QuayTat") ~= true
end

local function pickNear()
	table.clear(near)
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local origin = camera.CFrame.Position
	local list: { { fan: Fan, d: number } } = {}
	for model, fan in fans do
		if model.Parent == nil then
			fans[model] = nil
			continue
		end
		local d = (fan.center - origin).Magnitude
		if d <= RANGE then
			table.insert(list, { fan = fan, d = d })
		end
	end
	table.sort(list, function(a, b)
		return a.d < b.d
	end)
	for i = 1, math.min(#list, MAX_ACTIVE) do
		table.insert(near, list[i].fan)
	end
end

local function step(dt: number)
	for _, fan in near do
		local target = if wantsSpin(fan) then SPEED else 0
		local rate = if target > fan.speed then SPIN_UP else SPIN_DOWN
		if fan.speed < target then
			fan.speed = math.min(target, fan.speed + rate * dt)
		elseif fan.speed > target then
			fan.speed = math.max(target, fan.speed - rate * dt)
		end
		if fan.speed > 0 then
			fan.angle = (fan.angle + fan.speed * dt) % (math.pi * 2)
			local frame = CFrame.new(fan.center) * CFrame.Angles(0, fan.angle, 0)
			for part, base in fan.parts do
				part.CFrame = frame * base
			end
		end
	end
end

function FanSpin.Start()
	local count = 0
	for _, instance in workspace:GetDescendants() do
		addFan(instance)
		count += 1
		if count % SCAN_BATCH == 0 then
			task.wait()
		end
	end
	workspace.DescendantAdded:Connect(onAdded)
	workspace.DescendantRemoving:Connect(onRemoving)

	-- Quạt đang tắt sẵn (AmTat có từ trước khi vào) thì bắt đầu ở trạng thái đứng
	for _, fan in fans do
		fan.speed = if wantsSpin(fan) then SPEED else 0
	end

	local timer = 0
	pickNear()
	RunService.RenderStepped:Connect(function(dt: number)
		timer += dt
		if timer >= PICK_EVERY then
			timer = 0
			pickNear()
		end
		step(dt)
	end)
end

return FanSpin
