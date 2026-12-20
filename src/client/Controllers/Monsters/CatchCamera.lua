--!strict
-- Controllers/Monsters/CatchCamera (cụm K5, client) · tạm
-- Bị quái bắt (server gửi Fx "Caught"): camera bay tới ngay trước mặt quái, nhìn thẳng vào mặt,
-- giữ ở đó Config.Monster.CatchScareSeconds. Đứng xéo góc cũng vậy: vị trí camera tính theo hướng mặt quái.
-- Sau này chỗ này là animation hù. Server neo HumanoidRootPart cho đứng im; ở đây tắt điều khiển và
-- dừng animation chạy/đi (neo giữa lúc chạy thì Animate không nhận tốc độ 0, nhân vật kẹt tư thế chạy).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AudioDefs = require(ReplicatedStorage.Shared.Defs.AudioDefs)
local Net = require(ReplicatedStorage.Shared.Net)

-- Chạy sau camera mặc định và Camera (thân thật, Camera + 1) để ghi đè hướng nhìn
local RENDER_STEP_NAME = "CatchCamera"
local RENDER_PRIORITY = Enum.RenderPriority.Camera.Value + 10
local TURN_SECONDS = 0.25 -- thời gian camera bay tới trước mặt quái
local ZOOM_DISTANCE = 2.5 -- camera đặt trước mặt quái bấy nhiêu stud
local FACE_BELOW_TOP = 0.6 -- điểm nhìn: thấp hơn đỉnh đầu quái bấy nhiêu stud

local CatchCamera = {}

local player = Players.LocalPlayer
local controllers: { [string]: any } = {}

local playing = 0 -- tăng mỗi lần bị bắt; lần cũ hết giờ thì không gỡ nhầm lần mới

-- Chỗ đặt camera và điểm nhìn: trước mặt quái theo hướng thân quái (PrimaryPart), ngang tầm mặt
local function zoomShot(monster: Model): CFrame?
	local root = monster.PrimaryPart
	if monster.Parent == nil or root == nil then
		return nil
	end
	local cframe, size = monster:GetBoundingBox()
	local face = cframe.Position + Vector3.new(0, size.Y / 2 - FACE_BELOW_TOP, 0)
	local forward = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if forward.Magnitude < 0.01 then
		return nil
	end
	return CFrame.lookAt(face + forward.Unit * ZOOM_DISTANCE, face)
end

-- Quái hù từ xa (attribute HuTuXa, vd Shade: clip Hù lao ~8,7 stud vào người): camera giữ ở mắt người bị bắt,
-- quay nhìn thẳng mặt quái lúc bắt (đứng yên), để cú lao đâm thẳng vào màn hình (Nam 20/12)
local function eyeShot(monster: Model): CFrame?
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if monster.Parent == nil or head == nil or not head:IsA("BasePart") then
		return nil
	end
	local cframe, size = monster:GetBoundingBox()
	local face = cframe.Position + Vector3.new(0, size.Y / 2 - FACE_BELOW_TOP, 0)
	-- Nhìn vào chỗ mặt quái sẽ dừng sau cú lao (Animations.Scare, attribute DoiGocCuoi): mặt lao tới vào giữa màn hình
	local root = monster.PrimaryPart
	local folder = monster:FindFirstChild("Animations")
	local scare = folder and folder:FindFirstChild("Scare")
	local shift = scare and scare:GetAttribute("DoiGocCuoi")
	if root and typeof(shift) == "Vector3" then
		local move = root.CFrame:VectorToWorldSpace(Vector3.new(shift.X, 0, shift.Z))
		face += Vector3.new(move.X, 0, move.Z)
	end
	return CFrame.lookAt(head.Position, face)
end

-- Bật/tắt điều khiển di chuyển của PlayerModule mặc định (nếu có)
local function setControls(enabled: boolean)
	-- Không chờ: place này không phải lúc nào cũng có PlayerModule (WaitForChild sẽ treo cả cảnh bị bắt).
	-- Không có thì thôi, người chơi vẫn đứng im vì server neo HumanoidRootPart.
	local scripts = player:FindFirstChild("PlayerScripts")
	local playerModule = scripts and scripts:FindFirstChild("PlayerModule")
	if playerModule == nil then
		return
	end
	local ok, controls = pcall(function()
		return (require(playerModule :: any) :: any):GetControls()
	end)
	if ok and controls then
		if enabled then
			controls:Enable()
		else
			controls:Disable()
		end
	end
end

-- Đứng lại ngay: dừng các animation đang chạy và báo Humanoid tốc độ 0 để Animate chuyển sang đứng yên
local function stopMoving()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil then
		return
	end
	humanoid:Move(Vector3.zero)
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root.AssemblyLinearVelocity = Vector3.zero -- part neo vẫn giữ vận tốc cũ, Animate tưởng còn chạy
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if animator then
		for _, track in animator:GetPlayingAnimationTracks() do
			track:Stop(0.1)
		end
	end
	humanoid:ChangeState(Enum.HumanoidStateType.Running) -- Animate nghe Running(0) thì chơi idle
end

local function play(monster: Model, seconds: number)
	playing += 1
	local token = playing
	-- Âm hù theo loại quái (AudioDefs.Monsters[Kind].CatchStinger)
	local kind = monster:GetAttribute("Kind")
	local spec = if typeof(kind) == "string" then AudioDefs.Monsters[kind] else nil
	if spec and spec.CatchStinger and controllers.Audio then
		controllers.Audio.PlayStinger(spec.CatchStinger)
	end
	setControls(false)
	stopMoving()
	local camera = workspace.CurrentCamera
	local started = os.clock()
	local from = camera.CFrame
	local fixed = if monster:GetAttribute("HuTuXa") == true then eyeShot(monster) else nil
	RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, function()
		local shot = fixed or zoomShot(monster)
		if shot == nil then
			return
		end
		local alpha = math.clamp((os.clock() - started) / TURN_SECONDS, 0, 1)
		alpha = 1 - (1 - alpha) ^ 2 -- chậm dần cuối
		camera.CFrame = from:Lerp(shot, alpha)
	end)
	task.delay(seconds, function()
		if token == playing then
			RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
			setControls(true)
		end
	end)
end

function CatchCamera.Init(c: { [string]: any })
	controllers = c
end

function CatchCamera.Start()
	for _, spec in AudioDefs.Monsters do
		if spec.CatchStinger and controllers.Audio then
			controllers.Audio.WarmStinger(spec.CatchStinger) -- nạp sẵn để lần hù đầu không trễ
		end
	end
	Net.OnClient("Fx", function(kind: any, monster: any, seconds: any)
		if kind ~= "Caught" or typeof(monster) ~= "Instance" or not monster:IsA("Model") then
			return
		end
		play(monster, if typeof(seconds) == "number" then seconds else 3)
	end)
	player.CharacterRemoving:Connect(function()
		playing += 1
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
		setControls(true)
	end)
end

return CatchCamera
