--!strict
-- Tranh có mắt nhìn theo người chơi (hiệu ứng thuần phía client, không ảnh hưởng gameplay).
-- Map: Model tag TranhMat, bên trong có một Part mang Decal (ảnh tranh). Attribute trên Model:
--   MatTrai, MatPhai (Vector2 hoặc chuỗi "x, y"): tâm 2 mắt theo toạ độ 0..1 của mặt tranh (0,0 = góc trên trái)
--   CoMat (Vector2): cỡ hốc mắt (0..1) · ConNguoi (number): đường kính con ngươi theo bề ngang tranh
--   Lech (Vector2): con ngươi lệch tối đa khỏi tâm mắt (0..1) · TamNhin (number): stud, ngoài tầm thì mắt về giữa
--   ChopMin, ChopMax (number): khoảng giây giữa 2 lần chớp · DaoNgang (bool): lật chiều ngang nếu mắt nhìn ngược
-- Mỗi mắt là một khung bằng hốc mắt (cắt phần thừa), con ngươi tròn màu tối trượt bên trong; chớp mắt thì mí đen phủ hốc.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local TAG = "TranhMat"
local PUPIL_COLOR = Color3.fromRGB(18, 12, 12)
local LID_COLOR = Color3.fromRGB(10, 6, 6)

type Eye = { pupil: Frame, lid: Frame }
type Painting = {
	model: Instance,
	part: BasePart,
	face: Enum.NormalId,
	eyes: { Eye },
	lech: Vector2,
	range: number,
	flip: number,
	gaze: Vector2, -- -1..1, hướng con ngươi hiện tại
	nextBlink: number,
	blinkMin: number,
	blinkMax: number,
	gui: SurfaceGui,
}

local TranhMat = {}

local paintings: { [Instance]: Painting } = {}
local waiting: { [Instance]: RBXScriptConnection } = {} -- tranh chưa tải xong Decal
local player = Players.LocalPlayer

local function readVector2(value: any, fallback: Vector2): Vector2
	if typeof(value) == "Vector2" then
		return value
	elseif typeof(value) == "string" then
		local x, y = string.match(value, "([%-%d%.]+)%s*,%s*([%-%d%.]+)")
		if x and y then
			return Vector2.new(tonumber(x) or 0, tonumber(y) or 0)
		end
	end
	return fallback
end

local function readNumber(value: any, fallback: number): number
	return if typeof(value) == "number" then value else fallback
end

-- Bề ngang / bề cao của mặt tranh, để con ngươi tròn chứ không méo
local function faceAspect(part: BasePart, face: Enum.NormalId): number
	local s = part.Size
	if face == Enum.NormalId.Front or face == Enum.NormalId.Back then
		return s.X / s.Y
	elseif face == Enum.NormalId.Left or face == Enum.NormalId.Right then
		return s.Z / s.Y
	end
	return s.X / s.Z
end

local function makeEye(gui: SurfaceGui, center: Vector2, socket: Vector2, pupilSize: number, aspect: number): Eye
	local holder = Instance.new("Frame")
	holder.Name = "Mat"
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(center.X, center.Y)
	holder.Size = UDim2.fromScale(socket.X, socket.Y)
	holder.BackgroundTransparency = 1
	holder.ClipsDescendants = true
	holder.Parent = gui

	-- Con ngươi: đặt theo toạ độ của cả tranh rồi quy đổi vào trong hốc
	local pupil = Instance.new("Frame")
	pupil.Name = "ConNguoi"
	pupil.AnchorPoint = Vector2.new(0.5, 0.5)
	pupil.Position = UDim2.fromScale(0.5, 0.5)
	pupil.Size = UDim2.fromScale(pupilSize / socket.X, pupilSize * aspect / socket.Y)
	pupil.BackgroundColor3 = PUPIL_COLOR
	pupil.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = pupil
	pupil.Parent = holder

	local lid = Instance.new("Frame")
	lid.Name = "Mi"
	lid.Size = UDim2.fromScale(1, 1)
	lid.BackgroundColor3 = LID_COLOR
	lid.BorderSizePixel = 0
	lid.Visible = false
	lid.ZIndex = 2
	lid.Parent = holder

	return { pupil = pupil, lid = lid }
end

local function add(model: Instance)
	if paintings[model] then
		return
	end
	local decal = model:FindFirstChildWhichIsA("Decal", true)
	local part = if decal then decal.Parent else nil
	if decal == nil or part == nil or not part:IsA("BasePart") then
		-- StreamingEnabled: ruột tranh có thể chưa tải về; chờ Decal xuất hiện rồi thử lại
		if not waiting[model] then
			waiting[model] = model.DescendantAdded:Connect(function(d)
				if d:IsA("Decal") then
					local conn = waiting[model]
					waiting[model] = nil
					if conn then
						conn:Disconnect()
					end
					task.defer(add, model)
				end
			end)
		end
		return
	end
	local face = decal.Face
	local aspect = faceAspect(part, face)

	local gui = Instance.new("SurfaceGui")
	gui.Name = "TranhMat_Mat"
	gui.Face = face
	gui.Adornee = part
	gui.LightInfluence = 1
	gui.ZOffset = 1
	gui.ClipsDescendants = true
	gui.Parent = player:WaitForChild("PlayerGui")

	local socket = readVector2(model:GetAttribute("CoMat"), Vector2.new(0.07, 0.04))
	local pupilSize = readNumber(model:GetAttribute("ConNguoi"), 0.025)
	local eyes = {
		makeEye(gui, readVector2(model:GetAttribute("MatTrai"), Vector2.new(0.4, 0.37)), socket, pupilSize, aspect),
		makeEye(gui, readVector2(model:GetAttribute("MatPhai"), Vector2.new(0.6, 0.37)), socket, pupilSize, aspect),
	}
	local blinkMin = readNumber(model:GetAttribute("ChopMin"), 6)
	local blinkMax = math.max(blinkMin, readNumber(model:GetAttribute("ChopMax"), 12))

	paintings[model] = {
		model = model,
		part = part,
		face = face,
		eyes = eyes,
		lech = readVector2(model:GetAttribute("Lech"), Vector2.new(0.024, 0.01)),
		range = readNumber(model:GetAttribute("TamNhin"), 25),
		flip = if model:GetAttribute("DaoNgang") == true then -1 else 1,
		gaze = Vector2.zero,
		nextBlink = os.clock() + blinkMin + math.random() * (blinkMax - blinkMin),
		blinkMin = blinkMin,
		blinkMax = blinkMax,
		gui = gui,
	}
end

local function remove(model: Instance)
	local conn = waiting[model]
	if conn then
		conn:Disconnect()
		waiting[model] = nil
	end
	local p = paintings[model]
	if p then
		p.gui:Destroy()
		paintings[model] = nil
	end
end

-- Hướng tới người xem, chiếu lên mặt tranh: x sang phải (theo người đứng nhìn tranh), y xuống dưới; mỗi trục -1..1
local function targetGaze(p: Painting, target: Vector3): Vector2
	local cf = p.part.CFrame
	local normal = cf:VectorToWorldSpace(Vector3.FromNormalId(p.face))
	local up = if math.abs(normal.Y) > 0.9 then cf.LookVector else cf.UpVector
	local right = up:Cross(normal)
	local offset = target - cf.Position
	local dist = offset.Magnitude
	if dist < 0.01 or offset:Dot(normal) <= 0 then
		return Vector2.zero -- đứng sau tranh
	end
	local dir = offset / dist
	return Vector2.new(math.clamp(dir:Dot(right) * 2, -1, 1) * p.flip, math.clamp(-dir:Dot(up) * 2, -1, 1))
end

local function viewerPosition(): Vector3?
	local character = player.Character
	local head = if character then character:FindFirstChild("Head") else nil
	if head and head:IsA("BasePart") then
		return head.Position
	end
	local camera = workspace.CurrentCamera
	return if camera then camera.CFrame.Position else nil
end

local accum = 0

local function update(dt: number)
	accum += dt
	local step = 1 / Config.TranhMat.UpdateHz
	if accum < step then
		return
	end
	local elapsed = accum
	accum = 0
	local viewer = viewerPosition()
	local now = os.clock()
	local alpha = 1 - math.exp(-Config.TranhMat.FollowSpeed * elapsed)
	for model, p in paintings do
		if not p.part:IsDescendantOf(workspace) then
			-- tranh bị stream ra ngoài: gỡ mắt, chờ tải lại
			remove(model)
			task.defer(add, model)
			continue
		end
		local want = Vector2.zero
		if viewer and (viewer - p.part.Position).Magnitude <= p.range then
			want = targetGaze(p, viewer)
		end
		p.gaze = p.gaze:Lerp(want, alpha)

		local blinking = false
		if now >= p.nextBlink then
			blinking = true
			if now >= p.nextBlink + Config.TranhMat.BlinkSeconds then
				p.nextBlink = now + p.blinkMin + math.random() * (p.blinkMax - p.blinkMin)
				blinking = false
			end
		end

		for _, eye in p.eyes do
			local holder = eye.pupil.Parent :: Frame
			local socket = holder.Size
			local ox = p.gaze.X * p.lech.X / socket.X.Scale
			local oy = p.gaze.Y * p.lech.Y / socket.Y.Scale
			eye.pupil.Position = UDim2.fromScale(0.5 + ox, 0.5 + oy)
			eye.lid.Visible = blinking
		end
	end
end

function TranhMat.Init(_controllers) end

function TranhMat.Start()
	for _, model in CollectionService:GetTagged(TAG) do
		task.spawn(add, model)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)
	RunService.RenderStepped:Connect(update)
end

return TranhMat
