--!strict
-- Controllers/Presentation/FanSpin (cụm K7 Trình bày, phía client)
-- Quạt trần quay: mọi Model tên QuatTranDon / QuatTran trong Workspace quay quanh trục đứng qua tâm quạt.
--   - Chỉ xoay trên client (CFrame của các Part trong quạt), không đụng server, không đổi va chạm.
--   - Quạt có Attribute AmTat = true (KeyRackService ghi khi node ImKhiXongNode xong, vd tắt quạt của task
--     Dọn phòng TĐ9 hay Tắt quạt) thì quay chậm dần rồi đứng; AmTat bỏ đi thì quay lại.
--   - Quạt có Attribute QuayTat = true thì luôn đứng yên (quạt hỏng, quạt trang trí).
--   - Chỉ quạt trong RANGE stud quanh camera được cập nhật mỗi frame, tối đa MAX_ACTIVE quạt gần nhất,
--     quạt xa giữ nguyên góc đang có.
-- Streaming (map bật StreamingEnabled): Model quạt và từng Part của nó stream vào lúc khác nhau, nên Part nào
-- vào sau thì gắn thêm vào quạt; Part stream ra thì bỏ.
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local FAN_NAMES: { [string]: boolean } = {
	QuatTranDon = true,
	QuatTran = true,
}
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
	angle: number,
	speed: number,
}

local FanSpin = {}

local fans: { [Model]: Fan } = {}
local near: { Fan } = {}

-- Part mới của quạt: còn ở góc 0 như trong Studio, nên lấy CFrame hiện tại làm gốc
local function addPart(fan: Fan, part: BasePart)
	if fan.parts[part] == nil then
		fan.parts[part] = CFrame.new(fan.center):ToObjectSpace(part.CFrame)
	end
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
