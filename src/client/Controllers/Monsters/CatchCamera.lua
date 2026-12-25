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

-- Quái có xương mặt (bone "headfront", rig Guard/Intruder art mới): camera đặt NGAY TRƯỚC mặt THẬT của quái
-- (theo xương, chạy theo animation từng khung) và nhìn thẳng vào mặt, nên lúc nào cũng thấy mặt (Nam 20/12).
-- - Không dùng hộp bao: MeshPart có xương không chạy theo animation, clip hù cúi thì mặt tụt khỏi khung.
-- - Không đặt ở mắt người bị bắt: quái to (Intruder sâu ~4,6 stud) bắt ở cự ly ≤ 3,5 thì mắt nằm lọt trong thân nó.
-- - Hướng đặt camera = hướng mặt đang quay (xương đầu → headfront), không nằm ngang: lúc hù Intruder gù, mặt
--   úp xuống ~40°, đứng ngang trước mặt chỉ thấy đỉnh tấm bạt. Camera thấp hơn mặt, nhìn hất lên.
-- Khoảng cách theo cỡ quái; có tường/sàn chắn thì kéo camera lại gần mặt.
-- camera cách mặt = 0,35 × chiều cao quái (Guard 8,7 → 3,0; Intruder 9,8 → 3,4): xa hơn tầm vươn tay trong clip hù
-- (tay Intruder vươn tới ~2,6 trước thân) để móng không quét qua camera
local FACE_DISTANCE_PER_HEIGHT = 0.35
local FACE_DISTANCE_MIN, FACE_DISTANCE_MAX = 2.2, 3.5
local faceBones: { [Model]: Bone } = {}
local faceDirs: { [Model]: Vector3 } = {} -- hướng mặt đã làm mượt (khỏi giật theo từng khung anim)
local function faceShot(monster: Model): CFrame?
	local root = monster.PrimaryPart
	local bone = faceBones[monster]
	if bone == nil or bone.Parent == nil then
		local found = monster:FindFirstChild("headfront", true)
		bone = if found and found:IsA("Bone") then found else nil
		if bone then
			faceBones[monster] = bone
		end
	end
	if monster.Parent == nil or root == nil or bone == nil then
		return nil
	end
	local forward = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if forward.Magnitude < 0.01 then
		return nil
	end
	forward = forward.Unit
	local face = bone.TransformedWorldCFrame.Position
	local dir = forward
	local headBone = bone.Parent
	if headBone and headBone:IsA("Bone") then
		local d = face - headBone.TransformedWorldCFrame.Position
		if d.Magnitude > 0.01 and d.Unit:Dot(forward) > 0.2 then
			dir = d.Unit
		end
	end
	local last = faceDirs[monster]
	if last then
		dir = last:Lerp(dir, 0.25).Unit
	end
	faceDirs[monster] = dir
	local _, size = monster:GetBoundingBox()
	local distance = math.clamp(size.Y * FACE_DISTANCE_PER_HEIGHT, FACE_DISTANCE_MIN, FACE_DISTANCE_MAX)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { monster, player.Character :: Instance }
	-- Không lùi quá chỗ người bị bắt đang đứng: khoảng giữa mặt quái và người chắc chắn trống (quái vừa đi tới đó),
	-- còn sau lưng người có thể là tường/biển. Raycast không đủ: nhiều part tắt CanQuery (vd biển "BẢO VỆ"
	-- nhà 41) nên tia đi xuyên, camera chui vào trong biển (Nam báo 20/12 16:03).
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		local along = (head.Position - face):Dot(dir)
		distance = math.min(distance, math.max(along, 0.8))
	end
	local hit = workspace:Raycast(face, dir * distance, params)
	if hit then
		distance = math.max(0.8, (hit.Position - face).Magnitude - 0.3)
	end
	return CFrame.lookAt(face + dir * distance, face)
end

-- Quái hù từ xa (attribute HuTuXa, vd Shade: clip Hù lao ~8,7 stud vào người): camera giữ ở mắt người bị bắt,
-- quay nhìn thẳng mặt quái lúc bắt (đứng yên), để cú lao đâm thẳng vào màn hình (Nam 20/12)
-- (21/12) Lag thì cú lao và camera lệch hướng nhau: Fx "Caught" (RemoteEvent) tới trước khi vị trí/hướng mới của quái
-- (server vừa đặt lại lúc bắt) kịp sang máy này, nên trước đây camera khoá theo chỗ CŨ, còn clip Hù lại lao theo
-- hướng MỚI. Giờ: (1) server gửi kèm CFrame gốc của quái trong Fx, máy này đặt quái về đúng chỗ đó ngay
-- (eyeSnap); (2) điểm nhìn lưu theo toạ độ của gốc quái và tính lại mỗi khung (eyeShot), nên nếu gốc quái
-- trên máy này còn nhảy thì camera vẫn bám theo, cú lao và hướng nhìn luôn cùng một hướng.
local SNAP_DISTANCE = 0.5 -- gốc quái lệch chỗ server gửi quá bấy nhiêu stud (hoặc quá SNAP_ANGLE độ) thì đặt lại
local SNAP_ANGLE = 5
local EYE_FOLLOW = 12 -- sau khi quay xong, camera bám điểm nhìn mới nhanh cỡ này (1/giây, mượt khi quái còn nhảy)
local EYE_MIN_REACH = 1.4 -- mặt lao sát mắt hơn bấy nhiêu stud (hoặc qua khỏi mắt) thì đẩy quái lùi lại cho còn cách bấy nhiêu
local EYE_MAX_TILT = 20 -- độ: mặt quái cao hơn mắt người thì camera nâng lên chứ không ngửa quá mức này
local function eyeSnap(monster: Model, serverRoot: CFrame?)
	local root = monster.PrimaryPart
	if root == nil or serverRoot == nil then
		return
	end
	local off = (root.Position - serverRoot.Position).Magnitude
	local dot = math.clamp(root.CFrame.LookVector:Dot(serverRoot.LookVector), -1, 1)
	if off > SNAP_DISTANCE or math.deg(math.acos(dot)) > SNAP_ANGLE then
		-- Server neo gốc quái suốt cảnh hù (BossService.placeForScare), nên đặt ở đây giữ được tới khi server đổi
		root.CFrame = serverRoot
	end
end
-- Điểm nhìn (mặt quái sau cú lao) tính theo toạ độ của gốc quái
local function eyeTarget(monster: Model): Vector3?
	local root = monster.PrimaryPart
	if monster.Parent == nil or root == nil then
		return nil
	end
	local cframe, size = monster:GetBoundingBox()
	local face = cframe.Position + Vector3.new(0, size.Y / 2 - FACE_BELOW_TOP, 0)
	-- Nhìn vào chỗ mặt quái sẽ dừng sau cú lao (Animations.Scare, attribute DoiGocCuoi): mặt lao tới vào giữa màn hình
	local folder = monster:FindFirstChild("Animations")
	local scare = folder and folder:FindFirstChild("Scare")
	local shift = scare and scare:GetAttribute("DoiGocCuoi")
	if typeof(shift) == "Vector3" then
		local move = root.CFrame:VectorToWorldSpace(Vector3.new(shift.X, 0, shift.Z))
		face += Vector3.new(move.X, 0, move.Z)
	end
	return root.CFrame:PointToObjectSpace(face)
end
-- Hướng nằm ngang từ mắt người tới quái lúc bắt
local function eyeToward(monster: Model): Vector3?
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local root = monster.PrimaryPart
	if root == nil or head == nil or not head:IsA("BasePart") then
		return nil
	end
	local offset = Vector3.new(root.Position.X - head.Position.X, 0, root.Position.Z - head.Position.Z)
	return if offset.Magnitude > 0.05 then offset.Unit else nil
end
-- (Tiến 25/12) Hướng ngang vẫn theo điểm nhìn trên, còn độ ngửa theo mặt THẬT (xương headfront, từng khung). Sau cú lao
-- mặt Shade cao hơn mắt người 2 stud mà chỉ cách 1,4 stud, trước đây camera ngửa 46–50° và nhìn qua đầu nó: giờ camera
-- được nâng lên ngang tầm mặt (như bị nhấc bổng) để ngửa tối đa EYE_MAX_TILT.
-- toward (eyeToward): sau lưng Shade là tường thì server không lùi nó đủ xa, cú lao dài hơn khoảng cách nên mặt nó xuyên
-- qua người, camera quay ngược và nhìn vào gáy nó. Khi đó máy này đẩy cả con lùi lại, mặt dừng trước mắt EYE_MIN_REACH
local function eyeShot(monster: Model, target: Vector3, toward: Vector3): CFrame?
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local root = monster.PrimaryPart
	if monster.Parent == nil or root == nil or head == nil or not head:IsA("BasePart") then
		return nil
	end
	local eye = head.Position
	local at = root.CFrame:PointToWorldSpace(target)
	at += toward * math.max(EYE_MIN_REACH - (at - eye):Dot(toward), 0)
	local bone = monster:FindFirstChild("headfront", true)
	if bone and bone:IsA("Bone") then
		local face = bone.TransformedWorldCFrame.Position
		local back = toward * math.max(EYE_MIN_REACH - (face - eye):Dot(toward), 0)
		if back.Magnitude > 0.01 then
			root.CFrame += back -- gốc đang được server neo, đổi ở đây chỉ máy này thấy
			face += back
		end
		local flat = Vector3.new(at.X - eye.X, 0, at.Z - eye.Z)
		local reach = math.max((face - eye):Dot(flat.Unit), EYE_MIN_REACH)
		local rise = face.Y - eye.Y - reach * math.tan(math.rad(EYE_MAX_TILT))
		eye += Vector3.new(0, math.max(rise, 0), 0)
		at = eye + flat.Unit * reach + Vector3.new(0, face.Y - eye.Y, 0)
	end
	return CFrame.lookAt(eye, at)
end

-- Ánh sáng hắt lên mặt lúc hù (quái có attribute AnhSangHu = Color3, vd Shade đỏ; Nam 20/12).
-- Chỉ chạy ở client người bị bắt: 1 part vô hình dưới Camera mang SpotLight rọi vào mặt THẬT của quái
-- (xương headfront, bám theo clip Hù từng khung) từ phía camera, hơi thấp để hắt ngược lên kiểu phim kinh dị,
-- thêm PointLight nhỏ sát mặt cho cảm giác mặt tự phát sáng. Bật loé nhanh, chập chờn, tắt dần cuối cảnh.
local GLOW_STEP_NAME = "CatchGlow"
local GLOW_RISE = 0.08 -- giây bật lên
local GLOW_FADE = 0.4 -- giây tắt dần cuối
local GLOW_FROM_FACE = 1.6 -- đèn đặt trước mặt bấy nhiêu stud (về phía camera)
local GLOW_BELOW = 0.9 -- và thấp hơn mặt bấy nhiêu stud
local glowPart: BasePart? = nil
local function stopGlow()
	RunService:UnbindFromRenderStep(GLOW_STEP_NAME)
	if glowPart then
		glowPart:Destroy()
		glowPart = nil
	end
end
local function startGlow(monster: Model, seconds: number, token: number)
	stopGlow()
	local color = monster:GetAttribute("AnhSangHu")
	if typeof(color) ~= "Color3" then
		return
	end
	local camera = workspace.CurrentCamera
	local part = Instance.new("Part")
	part.Name = "AnhSangHu"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	local spot = Instance.new("SpotLight")
	spot.Color = color
	spot.Face = Enum.NormalId.Front
	spot.Angle = 55
	spot.Range = 5.5 -- ngắn: dồn sáng vào mặt, không hắt vòng đỏ to lên tường sau lưng
	spot.Shadows = false
	spot.Brightness = 0
	spot.Parent = part
	local point = Instance.new("PointLight")
	point.Color = color
	point.Range = 3.5
	point.Shadows = false
	point.Brightness = 0
	point.Parent = part
	part.Parent = camera
	glowPart = part
	local peakSpot = tonumber(monster:GetAttribute("AnhSangHuDoSang")) or 8
	local started = os.clock()
	RunService:BindToRenderStep(GLOW_STEP_NAME, RENDER_PRIORITY + 1, function()
		local t = os.clock() - started
		if token ~= playing or t > seconds or monster.Parent == nil then
			stopGlow()
			return
		end
		local bone = faceBones[monster]
		if bone == nil or bone.Parent == nil then
			local found = monster:FindFirstChild("headfront", true)
			bone = if found and found:IsA("Bone") then found else nil
			if bone then
				faceBones[monster] = bone
			end
		end
		local face: Vector3
		if bone then
			face = bone.TransformedWorldCFrame.Position
		else
			local cf, size = monster:GetBoundingBox()
			face = cf.Position + Vector3.new(0, size.Y / 2 - FACE_BELOW_TOP, 0)
		end
		local toCam = camera.CFrame.Position - face
		local flat = Vector3.new(toCam.X, 0, toCam.Z)
		if flat.Magnitude < 0.05 then
			return
		end
		local away = math.min(GLOW_FROM_FACE, flat.Magnitude * 0.6) -- mặt lao sát camera thì kéo đèn lại
		local pos = face + flat.Unit * away - Vector3.new(0, GLOW_BELOW, 0)
		part.CFrame = CFrame.lookAt(pos, face)
		local level = math.clamp(t / GLOW_RISE, 0, 1) * math.clamp((seconds - t) / GLOW_FADE, 0, 1)
		local flicker = 0.8 + 0.2 * math.noise(t * 9, token) + (if math.random() < 0.04 then -0.35 else 0)
		level *= math.clamp(flicker, 0.3, 1.1)
		spot.Brightness = peakSpot * level
		point.Brightness = peakSpot * 0.35 * level
	end)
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

local function play(monster: Model, seconds: number, serverRoot: CFrame?)
	faceDirs[monster] = nil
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
	-- Camera mặc định kéo vị trí về đầu người mỗi khung: phải nhớ khung vừa đặt, không đọc lại camera.CFrame để bám tiếp
	local held = from
	local fromAfar = monster:GetAttribute("HuTuXa") == true
	local target: Vector3? = nil
	local toward: Vector3? = nil
	if fromAfar then
		eyeSnap(monster, serverRoot)
		toward = eyeToward(monster)
		target = if toward then eyeTarget(monster) else nil
	end
	startGlow(monster, seconds, token)
	RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, function(dt: number)
		local shot = if target and toward then eyeShot(monster, target, toward) else (faceShot(monster) or zoomShot(monster))
		if shot == nil then
			return
		end
		local t = (os.clock() - started) / TURN_SECONDS
		if target and t >= 1 then
			-- Đã quay xong: bám điểm nhìn (đứng yên nếu quái không nhảy), mượt nếu gốc quái còn bị kéo về chỗ server
			held = held:Lerp(shot, 1 - math.exp(-EYE_FOLLOW * dt))
			camera.CFrame = held
			return
		end
		local alpha = math.clamp(t, 0, 1)
		alpha = 1 - (1 - alpha) ^ 2 -- chậm dần cuối
		held = from:Lerp(shot, alpha)
		camera.CFrame = held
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
	Net.OnClient("Fx", function(kind: any, monster: any, seconds: any, serverRoot: any)
		if kind ~= "Caught" or typeof(monster) ~= "Instance" or not monster:IsA("Model") then
			return
		end
		play(
			monster,
			if typeof(seconds) == "number" then seconds else 3,
			if typeof(serverRoot) == "CFrame" then serverRoot else nil
		)
	end)
	player.CharacterRemoving:Connect(function()
		playing += 1
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
		stopGlow()
		setControls(true)
	end)
end

return CatchCamera
