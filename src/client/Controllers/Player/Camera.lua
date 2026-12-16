--!strict
-- Controllers/Player/Camera (cụm K3, client) · B2.1
-- Góc nhìn thứ nhất "thân thật": nhìn xuống thấy thân, tay, chân của mình như mắt ngoài đời.
-- Đầu và mọi thứ trên đầu (tóc, mũ, kính) luôn ẩn; phụ kiện nào sát camera cũng ẩn,
-- để tầm nhìn không bị che dù tóc kiểu gì.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

-- Đẩy camera ra trước mặt (stud): nhìn xuống không thấy bên trong cổ, ngực.
-- Lớn quá thì dí sát tường camera có thể lọt qua tường.
local CAMERA_FORWARD = 0.6
-- Lưới an toàn: phụ kiện có phần nào cách camera dưới mức này (stud) thì ẩn trong frame đó
local CAMERA_CLEARANCE = 0.75
local RENDER_STEP_NAME = "ShowOwnBody"
-- Nằm bò (State Downed): camera hạ sát sàn và ra trước theo đầu (Controllers/Player/Crawl xoay thân).
-- Số tạm cho R15 mặc định; thấy camera lọt sàn hay cao quá thì chỉnh DOWNED_OFFSET.
local STANDING_OFFSET = Vector3.new(0, 0, -CAMERA_FORWARD)
local DOWNED_OFFSET = Vector3.new(0, -3.4, -2.6)
local OFFSET_SECONDS = 0.35 -- thời gian camera hạ xuống / nâng lên
-- Nằm bò chỉ ngước / cúi được một khúc (độ, dương là ngước lên). Góc ngang không giới hạn.
local DOWNED_PITCH_MIN = math.rad(-40)
local DOWNED_PITCH_MAX = math.rad(20)
local PITCH_RETURN_SPEED = math.rad(240) -- độ/giây: vừa ngã mà đang nhìn ngoài khoảng thì kéo dần về
-- Vào tủ (Kind Locker): quay camera ra phía cửa tủ (Thành 15/12). HidingService đặt HumanoidRootPart vào giữa tủ,
-- nhìn ra cửa; chờ tối đa bấy nhiêu giây cho vị trí đó về tới máy rồi xoay camera theo hướng thân.
local FACE_DOOR_WAIT = 1
local LOCKER_NEAR = 3 -- HumanoidRootPart cách PrimaryPart của tủ dưới bấy nhiêu stud là đã vào tủ

local Camera = {}

local player = Players.LocalPlayer
local bodyParts: { BasePart } = {}       -- thân, tay, chân: luôn hiện
local accessoryParts: { BasePart } = {}  -- phụ kiện không gắn vào đầu: hiện, trừ khi sát camera
local rebuildQueued = false
local humanoidRef: Humanoid? = nil -- humanoid của nhân vật hiện tại, để chỉnh CameraOffset theo State

-- Phụ kiện này có gắn vào đầu không, theo bất kỳ cách nào
local function isOnHead(accessory: Accessory, head: BasePart): boolean
	for _, descendant in accessory:GetDescendants() do
		-- 1. Điểm gắn trùng tên với điểm gắn trên đầu (cách Roblox tự đặt phụ kiện)
		if descendant:IsA("Attachment") and head:FindFirstChild(descendant.Name) then
			return true
		end
		-- 2. Nối vào đầu bằng khớp hoặc ràng buộc
		if descendant:IsA("JointInstance") or descendant:IsA("WeldConstraint") then
			local joint = descendant :: any
			if joint.Part0 == head or joint.Part1 == head then
				return true
			end
		elseif descendant:IsA("Constraint") then
			local constraint = descendant :: any
			local a0, a1 = constraint.Attachment0, constraint.Attachment1
			if (a0 and a0.Parent == head) or (a1 and a1.Parent == head) then
				return true
			end
		end
	end
	return false
end

-- Khối có hàn (Weld) vào đầu không, đi ngược theo chuỗi mối hàn (phụ kiện của MacDongPhuc
-- như mũ, băng đô, khăn, bùa là Part hàn vào Head, có món hàn nối tiếp qua món khác)
local function weldedToHead(part: BasePart, head: BasePart): boolean
	local current: BasePart? = part
	for _ = 1, 6 do
		if current == nil then
			return false
		end
		local nextPart: BasePart? = nil
		for _, child in current:GetChildren() do
			if child:IsA("JointInstance") then
				local joint = child :: any
				if joint.Part1 == current and joint.Part0 then
					nextPart = joint.Part0
					break
				end
			end
		end
		if nextPart == head then
			return true
		end
		current = nextPart
	end
	return false
end

-- Lập lại danh sách bộ phận (khi có nhân vật mới hoặc phụ kiện tải xong)
local function rebuild(character: Model)
	rebuildQueued = false
	table.clear(bodyParts)
	table.clear(accessoryParts)
	local headInstance = character:FindFirstChild("Head")
	local head = if headInstance and headInstance:IsA("BasePart") then headInstance else nil

	for _, descendant in character:GetDescendants() do
		-- Đầu luôn ẩn (Roblox tự ẩn ở first person). Khối gắn Attribute AnFirstPerson = true cũng luôn ẩn:
		-- dùng cho model mesh liền (đầu nằm chung mesh với thân) hoặc mesh đầu tách riêng.
		if not descendant:IsA("BasePart") or descendant == head or descendant:GetAttribute("AnFirstPerson") == true then
			continue
		end
		local accessory = descendant:FindFirstAncestorOfClass("Accessory")
		if accessory == nil then
			-- Đồ đội đầu của MacDongPhuc: không đưa vào danh sách nào, nên luôn ẩn với chính mình
			if head == nil or not weldedToHead(descendant, head) then
				table.insert(bodyParts, descendant)
			end
		elseif head == nil or not isOnHead(accessory, head) then
			table.insert(accessoryParts, descendant)
		end
		-- phụ kiện gắn vào đầu: không đưa vào danh sách nào, nên luôn ẩn
	end
end

local function queueRebuild(character: Model)
	if rebuildQueued then
		return
	end
	rebuildQueued = true
	task.defer(rebuild, character) -- gom nhiều phụ kiện thêm cùng lúc thành một lần lập lại
end

-- Phần này có bao trùm hoặc ở sát camera không (hộp của phần, nới thêm CAMERA_CLEARANCE)
local function nearCamera(part: BasePart, cameraPosition: Vector3): boolean
	local p = part.CFrame:PointToObjectSpace(cameraPosition)
	local h = part.Size / 2
	return math.abs(p.X) <= h.X + CAMERA_CLEARANCE
		and math.abs(p.Y) <= h.Y + CAMERA_CLEARANCE
		and math.abs(p.Z) <= h.Z + CAMERA_CLEARANCE
end

local function onCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.CameraOffset = Vector3.new(0, 0, -CAMERA_FORWARD)
	humanoidRef = humanoid
	rebuild(character)
	-- Tóc, mũ, áo tải sau khi nhân vật xuất hiện; mối nối phụ kiện cũng có thể tới sau
	character.DescendantAdded:Connect(function()
		queueRebuild(character)
	end)
end

-- Kẹp góc ngước / cúi của camera. Camera first person của Roblox đọc lại CurrentCamera.CFrame mỗi frame
-- để cộng chuột vào, nên kẹp ngay sau nó là giữ được, chuột kéo quá thì kéo ngược lại có tác dụng ngay.
local function clampPitch(dt: number)
	local camera = workspace.CurrentCamera
	local cf = camera.CFrame
	local look = cf.LookVector
	local pitch = math.asin(math.clamp(look.Y, -1, 1))
	local target = math.clamp(pitch, DOWNED_PITCH_MIN, DOWNED_PITCH_MAX)
	if target == pitch then
		return
	end
	local maxStep = PITCH_RETURN_SPEED * dt
	local newPitch = pitch + math.clamp(target - pitch, -maxStep, maxStep)
	local yaw = math.atan2(-look.X, -look.Z)
	camera.CFrame = CFrame.new(cf.Position) * CFrame.fromEulerAnglesYXZ(newPitch, yaw, 0)
end

-- Tủ (HidingSpot, Kind Locker) mà nhân vật đang đứng giữa
local function lockerAt(pos: Vector3): Model?
	for _, spot in CollectionService:GetTagged("HidingSpot") do
		if spot:IsA("Model") and spot:GetAttribute("Kind") == "Locker" then
			local primary = (spot :: Model).PrimaryPart
			if primary and (primary.Position - pos).Magnitude < LOCKER_NEAR then
				return spot :: Model
			end
		end
	end
	return nil
end

-- Vừa vào tủ: xoay camera nhìn thẳng ra cửa tủ (ngang tầm mắt). Camera first person của Roblox đọc lại
-- CurrentCamera.CFrame mỗi frame nên đặt một lần là giữ, sau đó người chơi vẫn xoay chuột bình thường.
local function faceLockerDoor()
	local deadline = os.clock() + FACE_DOOR_WAIT
	while os.clock() < deadline and player:GetAttribute("State") == "Hiding" do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and lockerAt(root.Position) then
			local look = root.CFrame.LookVector
			local flat = Vector3.new(look.X, 0, look.Z)
			if flat.Magnitude > 0.1 then
				local camera = workspace.CurrentCamera
				local pos = camera.CFrame.Position
				camera.CFrame = CFrame.lookAt(pos, pos + flat.Unit)
			end
			return
		end
		task.wait()
	end
end

function Camera.Start()
	player.CameraMode = Enum.CameraMode.LockFirstPerson

	player:GetAttributeChangedSignal("State"):Connect(function()
		if player:GetAttribute("State") == "Hiding" then
			task.spawn(faceLockerDoor)
		end
	end)

	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
	player.CharacterAdded:Connect(onCharacter)

	-- Chạy ngay SAU camera của Roblox (camera vừa ẩn cả người), rồi hiện lại những gì được phép
	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		local cameraPosition = workspace.CurrentCamera.CFrame.Position
		local state = player:GetAttribute("State")
		-- Đang trốn (tủ, buồng, gầm giường): ẩn cả người, vì trong chỗ hẹp xoay camera là thấy thân che kín màn hình.
		-- Đang nằm bò: camera nằm trong vùng thân đã ngả ra trước, cũng ẩn để không thấy bên trong người.
		local hiding = state == "Hiding" or state == "Downed"

		-- Hạ / nâng camera dần theo State
		local humanoid = humanoidRef
		if humanoid and humanoid.Parent then
			local target = if state == "Downed" then DOWNED_OFFSET else STANDING_OFFSET
			local current = humanoid.CameraOffset
			if current ~= target then
				local stepLength = (DOWNED_OFFSET - STANDING_OFFSET).Magnitude * dt / OFFSET_SECONDS
				local diff = target - current
				humanoid.CameraOffset = if diff.Magnitude <= stepLength then target else current + diff.Unit * stepLength
			end
		end
		if state == "Downed" then
			clampPitch(dt)
		end
		for _, part in bodyParts do
			part.LocalTransparencyModifier = if hiding then 1 else 0
		end
		for _, part in accessoryParts do
			part.LocalTransparencyModifier = if hiding or nearCamera(part, cameraPosition) then 1 else 0
		end
	end)
end

return Camera