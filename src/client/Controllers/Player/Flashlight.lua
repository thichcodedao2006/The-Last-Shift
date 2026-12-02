--!strict
-- Controllers/Player/Flashlight (cụm K3 Người chơi, phía client)
-- 1. Bấm F (Input "Flashlight") thì xin server bật/tắt đèn.
-- 2. Gửi hướng camera lên server (Remote Look) khoảng Config.Flashlight.LookPerSecond lần/giây,
--    bỏ qua khi hướng gần như không đổi. Server dùng hướng này cho quái và để xoay đèn mà người khác thấy.
-- 3. Đèn của chính mình: một Part vô hình trong Camera (chỉ máy này có) mang Hotspot + Spill, bám camera
--    mỗi frame, có làm mượt, lùi khỏi tường khi đứng sát, giảm sáng khi chiếu sát vật cản.
--    Bật/tắt theo đúng đèn server của mình (kể cả chớp pin yếu, chập đèn); đèn server của mình bị ẩn
--    trên máy này để không sáng gấp đôi.
-- Thông số hình ảnh: Shared/FlashlightLight.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local LightLook = require(ReplicatedStorage.Shared.FlashlightLight)
local Net = require(ReplicatedStorage.Shared.Net)
local Input = require(script.Parent.Input)

local Flashlight = {}

local SERVER_ATTACHMENT = "FlashlightAttachment" -- server tạo trong Head
local RENDER_STEP_NAME = "LocalFlashlight"
local SAME_DIRECTION = 0.9995 -- hướng gần như không đổi thì không gửi lại

local player = Players.LocalPlayer
local tier = LightLook.Tiers[LightLook.Quality] or LightLook.Tiers.High
local rig: Part
local hotspot: SpotLight
local spill: SpotLight? = nil
local serverHotspot: SpotLight? = nil -- đèn server của mình: quyết định lúc nào sáng
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
local smoothedLook: Vector3? = nil
local lastSent: Vector3? = nil
local sendTimer = 0

local function lookAt(from: Vector3, dir: Vector3): CFrame
	local up = if math.abs(dir.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
	return CFrame.lookAt(from, from + dir, up)
end

local function makeSpot(name: string, spec: { Brightness: number, Range: number, Angle: number }, shadows: boolean): SpotLight
	local light = Instance.new("SpotLight")
	light.Name = name
	light.Face = Enum.NormalId.Front -- Part nhìn theo hướng chiếu
	light.Brightness = spec.Brightness
	light.Range = spec.Range
	light.Angle = spec.Angle
	light.Color = LightLook.Color
	light.Shadows = shadows
	light.Enabled = false
	light.Parent = rig
	return light
end

-- Part vô hình mang đèn, nằm trong Camera nên chỉ máy này có
local function buildRig()
	rig = Instance.new("Part")
	rig.Name = "LocalFlashlight"
	rig.Size = Vector3.new(0.2, 0.2, 0.2)
	rig.Transparency = 1
	rig.Anchored = true
	rig.CanCollide = false
	rig.CanQuery = false
	rig.CanTouch = false
	rig.CastShadow = false
	hotspot = makeSpot("Hotspot", LightLook.Hotspot, tier.HotspotShadows)
	if tier.Spill then
		spill = makeSpot("Spill", LightLook.Spill, false)
	end
	rig.Parent = workspace.CurrentCamera
end

-- Nhân vật mới: bỏ qua nó khi raycast, ẩn đèn server của mình trên máy này
local function hideShadow(instance: Instance)
	if instance:IsA("BasePart") then
		instance.CastShadow = false -- chỉ trên máy này
	end
end

local function onCharacter(character: Model)
	serverHotspot = nil
	if LightLook.HideOwnShadow then
		for _, descendant in character:GetDescendants() do
			hideShadow(descendant)
		end
		character.DescendantAdded:Connect(hideShadow) -- phụ kiện, tóc tải sau
	end
	rayParams.FilterDescendantsInstances = { character, workspace.CurrentCamera }
	local head = character:WaitForChild("Head", 10)
	local attachment = head and head:WaitForChild(SERVER_ATTACHMENT, 10)
	if attachment == nil then
		return
	end
	for _, light in attachment:GetChildren() do
		if light:IsA("Light") then
			light.Brightness = 0 -- chỉ trên máy này; server không đổi Brightness sau khi tạo
			if light.Name == "Hotspot" and light:IsA("SpotLight") then
				serverHotspot = light
			end
		end
	end
end

-- Tìm lại đèn server trên đầu hiện tại (Head có thể bị thay khi MacDongPhuc mặc đồ)
local function currentServerHotspot(): SpotLight?
	local current = serverHotspot
	if current and current:IsDescendantOf(workspace) then
		return current
	end
	serverHotspot = nil
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local attachment = head and head:FindFirstChild(SERVER_ATTACHMENT)
	if attachment == nil then
		return nil
	end
	for _, light in attachment:GetChildren() do
		if light:IsA("Light") then
			light.Brightness = 0 -- chỉ trên máy này
			if light.Name == "Hotspot" and light:IsA("SpotLight") then
				serverHotspot = light
			end
		end
	end
	return serverHotspot
end

local function updateRig(dt: number, camera: Camera)
	local found = currentServerHotspot()
	local lit = found ~= nil and found.Enabled
	hotspot.Enabled = lit
	if spill then
		spill.Enabled = lit
	end
	if not lit then
		smoothedLook = nil
		return
	end

	local camCF = camera.CFrame
	local look = camCF.LookVector

	-- Làm mượt hướng: tiến dần tới hướng camera, càng lệch nhiều càng đuổi nhanh
	local current = smoothedLook
	if LightLook.Smoothing <= 0 or current == nil then
		current = look
	else
		local alpha = 1 - math.exp(-LightLook.Smoothing * dt)
		current = current:Lerp(look, alpha).Unit
	end
	smoothedLook = current

	-- Vị trí: lệch khỏi camera như cầm tay; có vật cản giữa camera và chỗ đó thì lùi lại trước tường
	local origin = camCF.Position
	local desired = camCF:PointToWorldSpace(LightLook.Offset)
	local toSource = desired - origin
	local position = desired
	local blocked = workspace:Raycast(origin, toSource, rayParams)
	if blocked then
		local back = math.max(blocked.Distance - LightLook.WallMargin, 0)
		position = origin + toSource.Unit * back
	end
	rig.CFrame = lookAt(position, current)

	-- Chiếu sát vật cản thì giảm sáng để không cháy sáng
	local dim = 1
	local front = workspace:Raycast(position, current * LightLook.NearDimDistance, rayParams)
	if front then
		local t = front.Distance / LightLook.NearDimDistance
		dim = LightLook.NearDimMin + (1 - LightLook.NearDimMin) * t
	end
	hotspot.Brightness = LightLook.Hotspot.Brightness * dim
	if spill then
		spill.Brightness = LightLook.Spill.Brightness * dim
	end
end

function Flashlight.Start()
	buildRig()

	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
	player.CharacterAdded:Connect(onCharacter)

	Input.Pressed:Connect(function(action)
		if action == "Flashlight" then
			Net.Fire("Flashlight", player:GetAttribute("FlashlightOn") ~= true)
		end
	end)

	local sendEvery = 1 / Config.Flashlight.LookPerSecond
	-- Chạy ngay sau khi camera cập nhật trong frame, để đèn không trễ một frame so với góc nhìn
	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		local camera = workspace.CurrentCamera
		if camera == nil then
			return
		end
		updateRig(dt, camera)

		-- Gửi hướng nhìn lên server theo nhịp, bỏ qua khi hướng gần như không đổi
		sendTimer += dt
		if sendTimer >= sendEvery then
			sendTimer = 0
			local look = camera.CFrame.LookVector
			if lastSent == nil or look:Dot(lastSent) < SAME_DIRECTION then
				lastSent = look
				Net.Fire("Look", look)
			end
		end
	end)
end

return Flashlight
