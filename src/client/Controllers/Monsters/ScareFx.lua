--!strict
-- Cảnh hù phía client (K5, Thành 02/12, bản thử). Server Monsters/ScareService gửi Fx "Scare":
--   ("Scare", "Door", CFrame chỗ đứng [, "Stand"]): quái hiện tại chỗ đó (chỉ máy mình thấy), lao thẳng vào camera,
--        bám sát mặt lắc người chơi GrabSeconds rồi biến mất (cửa hé). "Stand" (mở cửa thường): chỉ đứng yên
--        DoorStandSeconds rồi biến mất, sau đó nghe tiếng cười (LaughSound) tại chỗ đó.
--   ("Scare", "Mirror", part gương, đèn phòng?): đèn phòng tắt hẳn (chỉ máy mình), đèn vô hình rọi gương, mặt quái
--        hiện trong gương (nền vẫn là mặt kính) lao tới; hết animation thì biến mất, đèn phòng trả về như server.
--   ("Scare", "Ajar", cánh cửa, true/false): hé cánh cửa AjarDegrees độ / khép lại (chỉ máy mình). Server mở
--        cửa thật thì vị trí cánh từ server đè lên, không cần trả lại.
--   (13/12) ("Scare", "Rustle", vị trí, "Snap"|"Pass"): sột soạt ở bụi cây. Snap: gãy cành, im RustleSnapPause rồi
--        nghe chạy xa dần. Pass: hai tiếng sột soạt nối nhau, dịch ngang.
--   (13/12) ("Scare", "Breath", "Behind"|"Front"|"None"): tiếng thở sau gáy to dần; quay lại thì ma sau lưng
--        (Behind), hoặc sau lưng trống, âm nền tắt, quay lên trước mới thấy ma (Front), hoặc không có gì (None).
--        Không quay lại trong BreathWindowSeconds: tiếng thở tắt dần, nghe thì thầm.
--   (13/12) ("Scare", "Follow"): bước chân lặp lại bước của mình sau lưng; mình dừng thì nó bước thêm một bước rồi
--        im; quay nhìn về phía đó thì im ngay.
-- Model: ReplicatedStorage/ScareModels/<Config.Scare.Model> (R15). Animation tùy chọn: Folder "Anims" trong
-- model, Animation tên "Door" / "Mirror" (Attribute StartAt / EndAt: chỉ phát đoạn giữa hai mốc, tới EndAt thì dừng hình); không có thì chỉ lao bằng tween.
-- Vào game là nạp trước model (mesh, da, animation) và vẽ thử một lần trong khung ẩn, để lần hù đầu
-- không thấy model hiện dần; lỡ bị hù khi chưa nạp xong thì chờ tối đa READY_WAIT giây.
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local AudioDefs = require(ReplicatedStorage.Shared.Defs.AudioDefs)
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local ScareFx = {}

local SHAKE_STEP = "ScareFxShake"
local STINGER = "Stinger_Chase" -- AudioDefs (K7): tạm dùng chung âm giật mình với lúc bị dí
local WHISPER = "Mot_ThiTham"
local GLOW_COLOR = Color3.fromRGB(170, 190, 255)
local FACE_TINT = Color3.fromRGB(155, 162, 188) -- nhuộm da quái hù cửa cho giống mặt trong gương
local FACE_FILL = Color3.fromRGB(20, 24, 34) -- phủ tối, phẳng như trong gương
local FACE_LIGHT = Color3.fromRGB(205, 215, 235)
local AJAR_SECONDS = 3.5 -- cánh hé từ từ (1,6 → 3,5, Thành 16/12)
local AJAR_LIGHT_BRIGHTNESS = 0.8 -- (Thành 16/12) ánh xanh nhẹ ở khe cửa hé, cùng màu GLOW_COLOR của quái hù
local AJAR_LIGHT_RANGE = 9
local MIRROR_LIGHT = Color3.fromRGB(200, 212, 235) -- đèn vô hình rọi gương khi đèn phòng tắt
local MIRROR_FOV = 18 -- độ: ống kính camera trong gương (hẹp: cắt bớt đuôi tóc, ViewportFrame vẽ tóc không mượt)
local MIRROR_FAR = 12 -- stud: camera lúc đầu (mặt quái nhỏ, ở xa trong gương)
local MIRROR_NEAR = 4.4 -- stud: camera lúc lao tới (2,6 → 4,4: mặt cao ~2,4/3 gương, không bị viền gương cắt)
local GRAB_DISTANCE = 1.7 -- stud: mặt quái cách camera lúc bám mặt người chơi (cửa hé)
local VIEW_INSET = 0.06 -- phần chiều ngang màn hình ở mỗi mép không tính là đang nhìn thấy
local VIEW_MAX_PASS = 8
local VIEW_BLOCKED_SECONDS = 1
local GRAB_LUNGE = 0.25 -- giây: lao từ sau cửa vào camera
local GRAB_STEP = "ScareFxGrab"
local WARM_SECONDS = 2 -- vẽ thử model trong khung ẩn bấy nhiêu giây cho máy nạp xong mesh và da
local READY_WAIT = 3 -- bị hù khi chưa nạp xong: chờ tối đa bấy nhiêu giây
local PRELOAD_WAIT = 15 -- chờ tải mesh, ảnh da, animation tối đa bấy nhiêu giây

local player = Players.LocalPlayer
local controllers: { [string]: any } = {}
local warned = false
local ready = false

local function template(): Model?
	local folder = ReplicatedStorage:FindFirstChild("ScareModels")
	local model = folder and folder:FindFirstChild(Config.Scare.Model)
	if model and model:IsA("Model") then
		return model
	end
	if not warned then
		warned = true
		warn(`[ScareFx] Chưa có model ReplicatedStorage/ScareModels/{Config.Scare.Model}`)
	end
	return nil
end

-- Nạp trước: tải mesh, da (SurfaceAppearance), animation; rồi vẽ thử bản sao trong ViewportFrame 2×2 px
-- gần như trong suốt (vẽ thật mới đẩy da lên card màn hình), phát thử animation, xong mới bật `ready`
local function preloadBody()
	local folder = ReplicatedStorage:WaitForChild("ScareModels", 15)
	local base = folder and folder:WaitForChild(Config.Scare.Model, 5)
	if not (base and base:IsA("Model")) then
		ready = true
		return
	end
	-- PreloadAsync(model) không kéo ảnh của SurfaceAppearance, và script game không đọc được ColorMap… (chỉ plugin
	-- đọc được): danh sách id ảnh da ghi sẵn trên model ở Attribute "PreloadIds" (cách nhau dấu phẩy, ghi bằng plugin
	-- lúc đặt model). Thêm mesh và animation đọc được trực tiếp.
	local anims = base:FindFirstChild("Anims")
	local ids: { string } = {}
	local listed = base:GetAttribute("PreloadIds")
	if type(listed) == "string" then
		for id in string.gmatch(listed, "[^,%s]+") do
			table.insert(ids, id)
		end
	end
	if type(Config.Scare.LaughSound) == "string" and Config.Scare.LaughSound ~= "" then
		table.insert(ids, Config.Scare.LaughSound)
	end
	for _, d in base:GetDescendants() do
		if d:IsA("MeshPart") and d.MeshId ~= "" then
			table.insert(ids, d.MeshId)
		elseif d:IsA("Animation") and d.AnimationId ~= "" then
			table.insert(ids, d.AnimationId)
		end
	end
	pcall(function()
		ContentProvider:PreloadAsync(ids)
	end)
	-- PreloadAsync có thể trả về khi ảnh còn đang tải: chờ tới khi tải xong hết (tối đa PRELOAD_WAIT giây)
	local started = os.clock()
	while os.clock() - started < PRELOAD_WAIT do
		local pending = false
		for _, id in ids do
			local status = ContentProvider:GetAssetFetchStatus(id)
			if status ~= Enum.AssetFetchStatus.Success and status ~= Enum.AssetFetchStatus.Failure then
				pending = true
				break
			end
		end
		if not pending then
			break
		end
		task.wait(0.2)
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "ScareWarm"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	local frame = Instance.new("ViewportFrame")
	frame.Size = UDim2.fromOffset(2, 2)
	frame.BackgroundTransparency = 1
	frame.ImageTransparency = 0.98
	frame.Parent = gui
	local world = Instance.new("WorldModel")
	world.Parent = frame
	local model = base:Clone()
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = d.Name == "HumanoidRootPart"
		end
	end
	model:PivotTo(CFrame.new())
	model.Parent = world
	local view = Instance.new("Camera")
	view.CFrame = CFrame.lookAt(Vector3.new(0, 1, -8), Vector3.new(0, 1, 0))
	view.Parent = frame
	frame.CurrentCamera = view
	gui.Parent = player:WaitForChild("PlayerGui")
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid and anims then
		local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", humanoid)
		for _, a in anims:GetChildren() do
			if a:IsA("Animation") then
				pcall(function()
					(animator :: Animator):LoadAnimation(a):Play()
				end)
			end
		end
	end
	task.wait(WARM_SECONDS)
	gui:Destroy()
	ready = true
end

local function preload()
	local ok, err = pcall(preloadBody)
	if not ok then
		warn(`[ScareFx] Nạp trước quái lỗi: {err}`)
	end
	ready = true
end

local function waitReady()
	local started = os.clock()
	while not ready and os.clock() - started < READY_WAIT do
		task.wait(0.05)
	end
end

-- Âm hù (stinger, thì thầm) chỉ kéo dài Config.Scare.SoundSeconds rồi tắt dần, khỏi nghe dai sau cảnh hù
local function cut(handle: any)
	if handle == nil then
		return
	end
	task.delay(Config.Scare.SoundSeconds, function()
		pcall(function()
			handle:Stop(0.3)
		end)
	end)
end

local function play2D(id: string)
	local audio = controllers.Audio
	if audio and audio.Play2D then
		cut(audio.Play2D(id))
	end
end

local function playAt(id: string, pos: Vector3)
	local audio = controllers.Audio
	if audio and audio.PlayAt then
		cut(audio.PlayAt(id, pos))
	end
end

-- Rung camera + giật FOV. steady: lắc đều mạnh suốt (bị quái bám lắc), chỉ dịu ở 0,25 giây cuối
local function shake(seconds: number, strength: number, steady: boolean?)
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local started = os.clock()
	local baseFov = camera.FieldOfView
	RunService:UnbindFromRenderStep(SHAKE_STEP)
	RunService:BindToRenderStep(SHAKE_STEP, Enum.RenderPriority.Camera.Value + 2, function()
		local t = os.clock() - started
		if t >= seconds then
			RunService:UnbindFromRenderStep(SHAKE_STEP)
			camera.FieldOfView = baseFov
			return
		end
		if steady then
			local k = strength * math.clamp((seconds - t) / 0.25, 0, 1)
			camera.CFrame *= CFrame.Angles(
				math.rad(math.sin(t * 29) * k * 0.6 + (math.random() - 0.5) * k * 0.3),
				math.rad(math.sin(t * 23) * k + (math.random() - 0.5) * k * 0.3),
				math.rad(math.sin(t * 17) * k * 0.5)
			)
			camera.FieldOfView = baseFov - 4 * math.clamp((seconds - t) / 0.25, 0, 1)
			return
		end
		local k = (1 - t / seconds) * strength
		camera.CFrame *= CFrame.Angles(math.rad((math.random() - 0.5) * k), math.rad((math.random() - 0.5) * k), 0)
		camera.FieldOfView = baseFov - 8 * (1 - t / seconds)
	end)
end

-- Chuẩn bị bản sao: chỉ neo HumanoidRootPart (để Animator còn chạy), không va chạm, không chặn tia
local function prepare(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			d.Anchored = d.Name == "HumanoidRootPart"
		elseif d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		humanoid.PlatformStand = true
	end
end

-- Phát animation một lần (không lặp). Trả về số giây tới lúc hết đoạn cần phát (tới EndAt hoặc hết clip),
-- nil nếu không có animation; kèm track
local function playAnim(model: Model, name: string): (number?, AnimationTrack?)
	local anims = model:FindFirstChild("Anims")
	local anim = anims and anims:FindFirstChild(name)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not (anim and anim:IsA("Animation") and humanoid) then
		return nil
	end
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", humanoid)
	local ok, track = pcall(function()
		return (animator :: Animator):LoadAnimation(anim :: Animation)
	end)
	if not (ok and track) then
		return nil
	end
	track.Priority = Enum.AnimationPriority.Action
	track.Looped = false
	track:Play(0.05)
	-- Attribute StartAt trên Animation: bỏ qua đoạn đầu clip (vd nhịp lấy đà ngả ra sau)
	local startAt = anim:GetAttribute("StartAt")
	if type(startAt) == "number" and startAt > 0 then
		track.TimePosition = startAt
	else
		startAt = 0
	end
	local length = track.Length
	local waited = 0
	while length <= 0 and waited < 0.5 do -- clip chưa nạp xong thì chưa biết độ dài
		waited += task.wait()
		length = track.Length
	end
	-- Attribute EndAt: tới giây đó thì dừng hình, bỏ đoạn sau của clip
	local endAt = anim:GetAttribute("EndAt")
	if type(endAt) == "number" and endAt > (startAt :: number) then
		task.delay(endAt - (startAt :: number), function()
			if track.IsPlaying then
				track:AdjustSpeed(0)
			end
		end)
		return endAt - (startAt :: number), track
	end
	if length > 0 then
		return length - (startAt :: number), track
	end
	return nil, track
end

-- Đặt model sao cho đáy khung bao chạm `feet`, mặt theo hướng của `feet`
local function place(model: Model, feet: CFrame)
	model:PivotTo(feet)
	local box, size = model:GetBoundingBox()
	local bottom = box.Position.Y - size.Y / 2
	model:PivotTo(feet + Vector3.new(0, feet.Position.Y - bottom, 0))
end

local function fadeAndDestroy(model: Model, seconds: number)
	local info = TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 1 then
			TweenService:Create(d, info, { Transparency = 1 }):Play()
		elseif d:IsA("Decal") then
			TweenService:Create(d, info, { Transparency = 1 }):Play()
		elseif d:IsA("PointLight") then
			TweenService:Create(d, info, { Brightness = 0 }):Play()
		elseif d:IsA("Highlight") then
			TweenService:Create(d, info, { FillTransparency = 1 }):Play()
		end
	end
	task.delay(seconds + 0.05, function()
		model:Destroy()
	end)
end

-- `point` có nằm trong khung hình không (trừ viền VIEW_INSET); clear: và không bị vật đặc che (kính, part trong thì nhìn
-- xuyên qua). ignore: con ma đang xét
function ScareFx.InView(point: Vector3, clear: boolean?, ignore: Instance?): boolean
	local camera = workspace.CurrentCamera
	if camera == nil then
		return false
	end
	local size = camera.ViewportSize
	local at = camera:WorldToViewportPoint(point)
	local inset = size.X * VIEW_INSET
	if at.Z <= 0 or at.X < inset or at.X > size.X - inset or at.Y < 0 or at.Y > size.Y then
		return false
	end
	if not clear then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local list: { Instance } = {}
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(list, other.Character)
		end
	end
	if ignore then
		table.insert(list, ignore)
	end
	params.FilterDescendantsInstances = list
	local from = camera.CFrame.Position
	for _ = 1, VIEW_MAX_PASS do
		local hit = workspace:Raycast(from, point - from, params)
		if hit == nil then
			return true
		end
		if hit.Instance:IsA("Terrain") or hit.Instance.Transparency < 0.3 then
			return false
		end
		params:AddToFilter(hit.Instance)
	end
	return false
end

-- Chờ mặt ma vào khung hình, tối đa `seconds` giây. Trong khung hình mà bị che (cánh cửa đang quay) quá VIEW_BLOCKED_SECONDS
-- thì cũng tính là thấy. false: không nhìn tới, hoặc bị dí / gục giữa chừng
local function waitInView(model: Model, seconds: number): boolean
	local head = model:FindFirstChild("Head")
	local began = os.clock()
	local framed = 0
	while model.Parent ~= nil and os.clock() - began < seconds do
		local chased = player:GetAttribute("ChasedBy")
		if player:GetAttribute("State") ~= "Alive" or (type(chased) == "string" and chased ~= "") then
			return false
		end
		local point = if head and head:IsA("BasePart") then head.Position else model:GetPivot().Position
		if ScareFx.InView(point, true, model) then
			return true
		end
		local dt = RunService.Heartbeat:Wait()
		if ScareFx.InView(point) then
			framed += dt
			if framed >= VIEW_BLOCKED_SECONDS then
				return true
			end
		end
	end
	return false
end

-- Cho quái ngoài đời trông giống mặt trong gương (ViewportFrame): da xám xanh lạnh, tối và phẳng,
-- hốc mắt đen, ánh sáng lạnh rọi thẳng vào mặt từ phía trước (nhấp nháy)
local function ghostLook(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("SurfaceAppearance") then
			d.Color = FACE_TINT
		end
	end
	local highlight = Instance.new("Highlight")
	highlight.Adornee = model
	highlight.FillColor = FACE_FILL
	highlight.FillTransparency = 0.62
	highlight.OutlineTransparency = 1
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Parent = model

	local head = model:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return
	end
	local front = Instance.new("Attachment")
	front.Name = "FaceLight"
	front.CFrame = CFrame.new(0, 0.4, -2) -- trước mặt (mặt quái nhìn về -Z)
	front.Parent = head
	local light = Instance.new("PointLight")
	light.Color = FACE_LIGHT
	light.Range = 7
	light.Brightness = Config.Scare.FaceLightBrightness
	light.Shadows = false
	light.Parent = front
	task.spawn(function()
		while light.Parent do
			light.Brightness = if math.random() < 0.25
				then Config.Scare.FaceLightFlicker
				else Config.Scare.FaceLightBrightness
			task.wait(0.06 + math.random() * 0.08)
		end
	end)
end

-- Tiếng cười 3D tại một điểm (chỉ máy mình), tối đa LaughSeconds rồi tắt dần
local function playLaugh(position: Vector3)
	local id = Config.Scare.LaughSound
	if type(id) ~= "string" or id == "" then
		return
	end
	local anchor = Instance.new("Attachment")
	anchor.Name = "ScareLaugh"
	anchor.Parent = workspace.Terrain
	anchor.WorldPosition = position
	local sound = Instance.new("Sound")
	sound.SoundId = id
	sound.Volume = Config.Scare.LaughVolume
	sound.RollOffMinDistance = 6
	sound.RollOffMaxDistance = 45
	sound.Parent = anchor
	sound:Play()
	task.delay(Config.Scare.LaughSeconds, function()
		local fade = TweenService:Create(sound, TweenInfo.new(0.3), { Volume = 0 })
		fade:Play()
		fade.Completed:Wait()
		anchor:Destroy()
	end)
end

-- Khớp của part (AnimationConstraint hoặc Motor6D nối part cha → part này): khung khớp trên part cha (thế giới)
-- và hàm ghi Transform. Part1 = Part0 * A0 * Transform * A1⁻¹
local function jointOf(part: BasePart): (CFrame?, ((CFrame) -> ())?)
	for _, c in part:GetChildren() do
		if c:IsA("AnimationConstraint") then
			local a0, a1 = c.Attachment0, c.Attachment1
			if a0 and a1 and a1.Parent == part and a0.Parent and a0.Parent:IsA("BasePart") then
				local frame = (a0.Parent :: BasePart).CFrame * a0.CFrame
				return frame, function(t: CFrame)
					c.Transform = t
				end
			end
		elseif c:IsA("Motor6D") and c.Part1 == part and c.Part0 then
			local frame = c.Part0.CFrame * c.C0
			return frame, function(t: CFrame)
				c.Transform = t
			end
		end
	end
	return nil, nil
end

-- Phép quay (quanh gốc) đưa hướng a về hướng b
local function rotationBetween(a: Vector3, b: Vector3): CFrame
	local ua, ub = a.Unit, b.Unit
	local axis = ua:Cross(ub)
	local dot = math.clamp(ua:Dot(ub), -1, 1)
	if axis.Magnitude < 1e-4 then
		return CFrame.identity
	end
	return CFrame.fromAxisAngle(axis.Unit, math.acos(dot))
end

local function rotationOnly(cf: CFrame): CFrame
	return cf - cf.Position
end

-- Quay khớp sao cho phần thân con quay thêm D (quay trong không gian thế giới, tính từ tư thế nghỉ Transform = I)
local function rotateJoint(part: BasePart, worldDelta: CFrame)
	local frame, set = jointOf(part)
	if frame and set then
		local j = rotationOnly(frame)
		set(j:Inverse() * worldDelta * j)
	end
end

-- Dáng đứng khi mở cửa thường: hai tay buông xuôi, mặt nhìn thẳng vào mặt người chơi (cập nhật mỗi frame)
local function standPose(model: Model): () -> ()
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	local torso = model:FindFirstChild("UpperTorso") :: BasePart?
	local head = model:FindFirstChild("Head") :: BasePart?
	if not (root and torso and head) then
		return function() end
	end
	-- tay: hướng vai → khuỷu ở tư thế nghỉ, quay cho chỉ xuống đất (hơi xoè ra 6° cho khỏi lẫn vào hông)
	for _, side in { "Right", "Left" } do
		local upper = model:FindFirstChild(side .. "UpperArm") :: BasePart?
		local shoulder = upper and upper:FindFirstChild(side .. "ShoulderRigAttachment")
		local elbow = upper and upper:FindFirstChild(side .. "ElbowRigAttachment")
		if upper and shoulder and elbow and shoulder:IsA("Attachment") and elbow:IsA("Attachment") then
			local frame = jointOf(upper)
			if frame then
				-- tư thế nghỉ của cánh tay (Transform = I): Part1 = frame * A1⁻¹
				local rest = frame * shoulder.CFrame:Inverse()
				local armDir = rest:VectorToWorldSpace(elbow.Position - shoulder.Position)
				local outward = root.CFrame.RightVector * (if side == "Right" then 1 else -1)
				local target = (-root.CFrame.UpVector * math.cos(math.rad(6)) + outward * math.sin(math.rad(6)))
				rotateJoint(upper, rotationBetween(armDir, target))
			end
		end
	end
	-- đầu: mỗi frame quay về phía camera (mặt người chơi), giới hạn 70°
	local connection = RunService.RenderStepped:Connect(function()
		local camera = workspace.CurrentCamera
		if camera == nil or head.Parent == nil then
			return
		end
		local frame = jointOf(head)
		local neckAtt = head:FindFirstChild("NeckRigAttachment")
		if frame == nil or not (neckAtt and neckAtt:IsA("Attachment")) then
			return
		end
		local rest = frame * neckAtt.CFrame:Inverse()
		local want = camera.CFrame.Position - rest.Position
		local look = rest.LookVector
		local angle = math.acos(math.clamp(look.Unit:Dot(want.Unit), -1, 1))
		local limit = math.rad(70)
		local delta = rotationBetween(look, want)
		if angle > limit then
			local axis = look:Cross(want)
			delta = if axis.Magnitude > 1e-4 then CFrame.fromAxisAngle(axis.Unit, limit) else CFrame.identity
		end
		rotateJoint(head, delta)
	end)
	return function()
		connection:Disconnect()
	end
end

-- Dáng bám người chơi (cửa hé): hai tay duỗi thẳng đặt lên hai vai người chơi, đẩy tới lui như đang lắc,
-- đầu nhìn thẳng vào camera. Ghi Transform mỗi PreSimulation (sau khi Animator chạy) để đè lên animation.
local function grabPose(model: Model): () -> ()
	local head = model:FindFirstChild("Head") :: BasePart?
	local joints: { [Instance]: boolean } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("AnimationConstraint") or d:IsA("Motor6D") then
			joints[d] = true
		end
	end
	local started = os.clock()
	local connection = RunService.PreSimulation:Connect(function()
		local camera = workspace.CurrentCamera
		if camera == nil or model.Parent == nil then
			return
		end
		-- thân, chân, khuỷu, cổ tay về tư thế nghỉ (đứng thẳng, tay duỗi thẳng)
		for joint in joints do
			(joint :: any).Transform = CFrame.identity
		end
		local cam = camera.CFrame
		local t = os.clock() - started
		local push = math.sin(t * 22) * 0.18 -- đẩy tới lui: tay lắc vai người chơi
		for _, side in { "Right", "Left" } do
			local upper = model:FindFirstChild(side .. "UpperArm") :: BasePart?
			local shoulder = upper and upper:FindFirstChild(side .. "ShoulderRigAttachment")
			local elbow = upper and upper:FindFirstChild(side .. "ElbowRigAttachment")
			if upper and shoulder and elbow and shoulder:IsA("Attachment") and elbow:IsA("Attachment") then
				local frame = jointOf(upper)
				if frame then
					local rest = frame * shoulder.CFrame:Inverse()
					local armDir = rest:VectorToWorldSpace(elbow.Position - shoulder.Position)
					-- quái quay mặt về camera: tay phải quái đặt lên vai trái người chơi (bên trái camera) và ngược lại
					local across = if side == "Right" then -1 else 1
					local onShoulder = cam.Position + cam.RightVector * (0.85 * across) - Vector3.new(0, 1.1, 0)
						+ cam.LookVector * push
					rotateJoint(upper, rotationBetween(armDir, onShoulder - frame.Position))
				end
			end
		end
		if head and head.Parent then
			local frame = jointOf(head)
			local neckAtt = head:FindFirstChild("NeckRigAttachment")
			if frame and neckAtt and neckAtt:IsA("Attachment") then
				local rest = frame * neckAtt.CFrame:Inverse()
				rotateJoint(head, rotationBetween(rest.LookVector, cam.Position - rest.Position))
			end
		end
	end)
	return function()
		connection:Disconnect()
	end
end

-- Cửa hé: quái từ sau cửa lao thẳng vào camera, bám sát mặt người chơi và lắc GrabSeconds rồi biến mất.
-- Animation Door chỉ phát lúc lao tới; tới nơi thì hai tay đặt lên vai người chơi, lắc tới lui (grabPose).
-- turn: quay camera về phía ma trong TurnSeconds trước, rồi ma mới lao (ma tới từ ngoài khung hình)
local function scareDoor(spot: CFrame, hold: number?, turn: boolean?)
	waitReady()
	local base = template()
	local camera = workspace.CurrentCamera
	if base == nil or camera == nil then
		return
	end
	local model = base:Clone()
	prepare(model)
	place(model, spot)
	ghostLook(model)
	model.Parent = workspace
	play2D(STINGER)
	playAt(WHISPER, spot.Position)

	local head = model:FindFirstChild("Head")
	local headPart: BasePart? = if head and head:IsA("BasePart") then head else nil
	-- vị trí đầu so với pivot, đo lại mỗi frame (animation lao tới đẩy đầu ra trước pivot)
	local function headOffset(): Vector3
		return if headPart then model:GetPivot():PointToObjectSpace(headPart.Position) else Vector3.new(0, 2, 0)
	end
	-- pivot sao cho đầu quái ở headAt, mặt quay ngang về phía toward
	local function pivotFor(headAt: Vector3, toward: Vector3): CFrame
		local flat = Vector3.new(toward.X - headAt.X, 0, toward.Z - headAt.Z)
		local rot = if flat.Magnitude > 1e-3 then CFrame.lookAt(Vector3.zero, flat) else model:GetPivot().Rotation
		return CFrame.new(headAt - rot:VectorToWorldSpace(headOffset())) * rot
	end
	local startHead = model:GetPivot():PointToWorldSpace(headOffset())

	local _, track = playAnim(model, "Door")
	local stopPose: (() -> ())? = nil
	local grabSeconds = hold or Config.Scare.GrabSeconds
	local turnSeconds = if turn then Config.Scare.TurnSeconds else 0
	local started = os.clock() + turnSeconds
	local startRotation = camera.CFrame.Rotation
	-- chạy trước rung camera (Camera + 2): lấy hướng camera chưa rung, quái rung riêng
	RunService:UnbindFromRenderStep(GRAB_STEP)
	RunService:BindToRenderStep(GRAB_STEP, Enum.RenderPriority.Camera.Value + 1, function()
		if model.Parent == nil then
			RunService:UnbindFromRenderStep(GRAB_STEP)
			return
		end
		local t = os.clock() - started
		if t < 0 then
			local a = 1 + t / turnSeconds
			local at = camera.CFrame.Position
			local face = CFrame.lookAt(at, model:GetPivot():PointToWorldSpace(headOffset())).Rotation
			camera.CFrame = CFrame.new(at) * startRotation:Lerp(face, a * a * (3 - 2 * a))
			return
		end
		local cam = camera.CFrame
		local target = cam.Position + cam.LookVector * GRAB_DISTANCE
		if t < GRAB_LUNGE then
			local a = t / GRAB_LUNGE
			model:PivotTo(pivotFor(startHead:Lerp(target, a * a), cam.Position))
		else
			local j = 0.05
			local jitter = Vector3.new((math.random() - 0.5) * j, (math.random() - 0.5) * j, (math.random() - 0.5) * j)
			model:PivotTo(pivotFor(target + jitter, cam.Position))
		end
		-- lao tới nơi: bỏ animation, hai tay đặt lên vai người chơi và lắc (grabPose)
		if t >= GRAB_LUNGE and stopPose == nil then
			if track then
				track:Stop(0.08)
			end
			stopPose = grabPose(model)
		end
	end)
	task.delay(turnSeconds + GRAB_LUNGE, function()
		shake(grabSeconds, Config.Scare.GrabShake, true)
	end)
	task.delay(turnSeconds + GRAB_LUNGE + grabSeconds, function()
		RunService:UnbindFromRenderStep(GRAB_STEP)
		if stopPose then
			stopPose()
		end
		fadeAndDestroy(model, 0.12)
	end)
end

-- Mở cửa thường: quái chỉ đứng yên sau khung cửa (hai tay buông xuôi, mặt nhìn người chơi), không lao tới,
-- không rung màn hình; sau DoorStandSeconds thì biến mất
local function scareDoorStand(spot: CFrame, hold: number?)
	waitReady()
	local base = template()
	if base == nil then
		return
	end
	local model = base:Clone()
	prepare(model)
	place(model, spot)
	ghostLook(model)
	model.Parent = workspace
	RunService.Heartbeat:Wait() -- cho khớp đặt part đúng chỗ rồi mới tính dáng
	local stopPose = standPose(model)
	if not waitInView(model, Config.Scare.DoorSeenWaitSeconds) then
		stopPose()
		model:Destroy() -- mở cửa mà không nhìn vào: ma mất, không ai biết
		return
	end
	play2D(STINGER) -- âm giật mình giống lúc bị quái phát hiện (ChaseStinger), tối đa SoundSeconds
	playAt(WHISPER, spot.Position)
	task.delay(hold or Config.Scare.DoorStandSeconds, function()
		stopPose()
		fadeAndDestroy(model, 0.12)
		playLaugh(spot.Position + Vector3.new(0, 4, 0)) -- biến mất rồi còn nghe cười ở chỗ đó
	end)
end

-- Gương: SurfaceGui trên mặt gương quay về phía camera, ViewportFrame chiếu mặt quái lao tới
local function faceToward(part: BasePart, point: Vector3): Enum.NormalId
	local rel = part.CFrame:PointToObjectSpace(point)
	local s = part.Size
	-- trục mỏng nhất là mặt gương
	if s.X <= s.Y and s.X <= s.Z then
		return if rel.X >= 0 then Enum.NormalId.Right else Enum.NormalId.Left
	elseif s.Y <= s.Z then
		return if rel.Y >= 0 then Enum.NormalId.Top else Enum.NormalId.Bottom
	end
	return if rel.Z >= 0 then Enum.NormalId.Back else Enum.NormalId.Front
end

-- Tắt hẳn đèn phòng (chỉ máy mình) trong lúc hù gương. Server vẫn điều khiển đèn (LightingService), nên giữ tắt
-- mỗi frame; trả về hàm trả đèn lại: đèn sáng (trừ khi cả map mất điện, NightState.PowerOut), phần bóng Neon từng
-- thấy sáng thì trả lại Neon. Không lấy giá trị Enabled server đẩy trong lúc hù: tín hiệu Changed chạy trễ (Deferred)
-- nên lẫn cả giá trị false do chính mình ép, đèn kẹt tắt sau cảnh hù.
local function darkenLamp(lamp: Instance?): () -> ()
	if lamp == nil then
		return function() end
	end
	local lights: { [Light]: boolean } = {}
	local parts: { [BasePart]: Enum.Material } = {}
	local neonSeen: { [BasePart]: boolean } = {}
	local conns: { RBXScriptConnection } = {}
	local function watch(d: Instance)
		if d:IsA("Light") then
			lights[d] = true
			-- server đẩy đèn sáng (nhịp chớp cuối) thì tắt lại ngay, không đợi Heartbeat, khỏi lóe 1 frame
			table.insert(conns, d:GetPropertyChangedSignal("Enabled"):Connect(function()
				if d.Enabled then
					d.Enabled = false
				end
			end))
		elseif d:IsA("BasePart") and (d.Material == Enum.Material.Neon or d.Material == Enum.Material.SmoothPlastic) then
			parts[d] = d.Material
			neonSeen[d] = d.Material == Enum.Material.Neon
			table.insert(conns, d:GetPropertyChangedSignal("Material"):Connect(function()
				if d.Material == Enum.Material.Neon then
					neonSeen[d] = true
					d.Material = Enum.Material.SmoothPlastic
				end
			end))
		end
	end
	watch(lamp)
	for _, d in lamp:GetDescendants() do
		watch(d)
	end
	local function force()
		for light in lights do
			light.Enabled = false
		end
		for part in parts do
			part.Material = Enum.Material.SmoothPlastic
		end
	end
	force()
	table.insert(conns, RunService.Heartbeat:Connect(force))
	return function()
		for _, c in conns do
			c:Disconnect()
		end
		local nightState = ReplicatedStorage:FindFirstChild("NightState")
		local powered = not (nightState and nightState:GetAttribute("PowerOut") == true)
		local anyOn = false
		for light in lights do
			light.Enabled = powered
			anyOn = anyOn or powered
		end
		for part, material in parts do
			part.Material = if anyOn and neonSeen[part] then Enum.Material.Neon
				elseif anyOn then material
				else Enum.Material.SmoothPlastic
		end
	end
end

-- Đèn vô hình (chỉ máy mình) rọi vào mặt gương cho thấy rõ gương và mặt quái khi đèn phòng đã tắt
local function mirrorLight(mirror: BasePart, toward: Vector3): BasePart
	local holder = Instance.new("Part")
	holder.Name = "ScareMirrorLight"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CastShadow = false
	holder.Transparency = 1
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	holder.Position = mirror.Position + toward * 2.5 + Vector3.new(0, 0.5, 0)
	local light = Instance.new("PointLight")
	light.Color = MIRROR_LIGHT
	light.Range = 9
	light.Brightness = 1.4
	light.Shadows = false
	light.Parent = holder
	holder.Parent = workspace
	return holder
end

local function scareMirror(mirror: BasePart, hold: number?, lamp: Instance?)
	waitReady()
	local base = template()
	local camera = workspace.CurrentCamera
	if base == nil or camera == nil then
		return
	end
	local face = faceToward(mirror, camera.CFrame.Position)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "ScareMirror"
	gui.Adornee = mirror
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 80
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false

	local frame = Instance.new("ViewportFrame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1 -- nền trong suốt: vẫn thấy mặt kính gương thật, chỉ có mặt quái hiện lên
	frame.ImageTransparency = 1
	frame.Ambient = Color3.fromRGB(120, 130, 150)
	frame.LightColor = GLOW_COLOR
	frame.LightDirection = Vector3.new(0, -0.4, -1)
	frame.Parent = gui

	local world = Instance.new("WorldModel")
	world.Parent = frame
	local model = base:Clone()
	prepare(model)
	model:PivotTo(CFrame.new())
	model.Parent = world

	local head = model:FindFirstChild("Head")
	local headPos = if head and head:IsA("BasePart") then head.Position else model:GetBoundingBox().Position + Vector3.new(0, 2, 0)
	local view = Instance.new("Camera")
	-- ống kính hẹp, camera lùi xa: lúc lao tới mặt vẫn kín gương nhưng camera không sát đầu, tóc không bị cắt
	view.FieldOfView = MIRROR_FOV
	frame.CurrentCamera = view
	view.Parent = frame
	-- camera trước mặt quái (model nhìn về -Z), lùi xa rồi quái "lao" tới bằng cách kéo camera lại gần
	local far = CFrame.lookAt(headPos + Vector3.new(0, -0.3, -MIRROR_FAR), headPos + Vector3.new(0, -0.3, 0))
	local near = CFrame.lookAt(headPos + Vector3.new(0, 0.05, -MIRROR_NEAR), headPos + Vector3.new(0, 0.05, 0))
	view.CFrame = far

	-- đèn phòng tắt hẳn, chỉ còn đèn vô hình rọi gương
	local restoreLamp = darkenLamp(lamp)
	local toward = (camera.CFrame.Position - mirror.Position)
	local normal = mirror.CFrame:VectorToWorldSpace(Vector3.FromNormalId(face))
	local glow = mirrorLight(mirror, if normal:Dot(toward) >= 0 then normal else -normal)

	gui.Parent = player:WaitForChild("PlayerGui")
	-- đèn vừa tắt hẳn: chỉ còn gương tối và tiếng thì thầm, MirrorDarkSeconds sau mặt quái mới hiện
	playAt(WHISPER, mirror.Position)
	task.wait(Config.Scare.MirrorDarkSeconds)
	if gui.Parent == nil then
		glow:Destroy()
		restoreLamp()
		return
	end
	local animSeconds = playAnim(model, "Mirror")

	-- mặt quái hiện dần trong gương (nền giữ màu gương)
	TweenService:Create(frame, TweenInfo.new(0.15), { ImageTransparency = 0 }):Play()
	-- đứng im nhìn một nhịp rồi lao tới
	task.delay(0.35, function()
		if view.Parent then
			TweenService:Create(view, TweenInfo.new(0.28, Enum.EasingStyle.Quart, Enum.EasingDirection.In), { CFrame = near }):Play()
		end
	end)
	task.delay(0.6, function()
		play2D(STINGER)
		shake(0.7, 3.5)
	end)
	-- phát hết animation là biến mất luôn, đèn phòng sáng lại
	local show = hold or animSeconds or Config.Scare.ShowSeconds
	task.delay(show, function()
		local fade = TweenService:Create(frame, TweenInfo.new(0.12), { ImageTransparency = 1 })
		fade:Play()
		fade.Completed:Wait()
		gui:Destroy()
		glow:Destroy()
		restoreLamp()
	end)
end

-- Cửa hé ---------------------------------------------------------------------

local ajarClosed: { [Instance]: CFrame } = {} -- cánh đang hé → pivot lúc đóng
local ajarGlow: { [Instance]: BasePart } = {} -- cánh đang hé → khối vô hình mang ánh xanh ở khe cửa

-- Âm cửa giống lúc mở cửa thật (WorldAudio.doorSoundOf): Attribute AmCua trên cánh / Model cửa, không thì theo Kieu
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

local function removeGlow(node: Instance)
	local glow = ajarGlow[node]
	ajarGlow[node] = nil
	if glow then
		local light = glow:FindFirstChildOfClass("PointLight")
		if light then
			local fade = TweenService:Create(light, TweenInfo.new(0.4), { Brightness = 0 })
			fade.Completed:Connect(function()
				glow:Destroy()
			end)
			fade:Play()
		else
			glow:Destroy()
		end
	end
end

-- Ánh xanh nhẹ ở khe cửa (mép cánh xa bản lề), sáng dần theo cánh hé
local function addGlow(node: PVInstance, pivot: Vector3)
	local cf: CFrame, size: Vector3
	if node:IsA("Model") then
		cf, size = node:GetBoundingBox()
	elseif node:IsA("BasePart") then
		cf, size = node.CFrame, node.Size
	else
		return
	end
	local center = cf.Position
	local away = Vector3.new(center.X - pivot.X, 0, center.Z - pivot.Z) -- từ bản lề ra mép cửa
	local gap = center + away -- mép cánh phía khe
	local glow = Instance.new("Part")
	glow.Name = "AjarGlow"
	glow.Size = Vector3.new(0.2, 0.2, 0.2)
	glow.Transparency = 1
	glow.Anchored = true
	glow.CanCollide = false
	glow.CanQuery = false
	glow.CanTouch = false
	glow.CastShadow = false
	glow.Position = Vector3.new(gap.X, center.Y + size.Y * 0.1, gap.Z)
	local light = Instance.new("PointLight")
	light.Color = GLOW_COLOR
	light.Range = AJAR_LIGHT_RANGE
	light.Brightness = 0
	light.Shadows = false
	light.Parent = glow
	glow.Parent = workspace
	ajarGlow[node] = glow
	TweenService:Create(light, TweenInfo.new(AJAR_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{ Brightness = AJAR_LIGHT_BRIGHTNESS }):Play()
end

local function rotateAbout(cf: CFrame, pivot: Vector3, angle: number): CFrame
	return CFrame.new(pivot) * CFrame.Angles(0, angle, 0) * CFrame.new(-pivot) * cf
end

local function setAjar(leaf: Instance, open: boolean)
	if not leaf:IsA("PVInstance") then
		return
	end
	local node = leaf :: PVInstance
	if not open then
		local closed = ajarClosed[node]
		ajarClosed[node] = nil
		removeGlow(node)
		if closed and node:GetAttribute("Open") == false then
			node:PivotTo(closed)
		end
		return
	end
	local hinge = node:FindFirstChild("BanLe", true)
	if not (hinge and hinge:IsA("Attachment")) or ajarClosed[node] then
		return
	end
	local huong = node:GetAttribute("HuongMo")
	local current: Instance? = node.Parent
	while huong == nil and current and current ~= workspace do
		huong = current:GetAttribute("HuongMo")
		current = current.Parent
	end
	if huong ~= 1 and huong ~= -1 then
		huong = 1
	end
	local closed = node:GetPivot()
	ajarClosed[node] = closed
	-- server mở / đóng cửa thật: vị trí cánh từ server đè lên, bỏ trạng thái hé
	local conn: RBXScriptConnection? = nil
	conn = node:GetAttributeChangedSignal("Open"):Connect(function()
		if ajarClosed[node] == closed then
			ajarClosed[node] = nil
		end
		removeGlow(node)
		if conn then
			conn:Disconnect()
		end
	end)
	local pivot = (hinge :: Attachment).WorldPosition
	-- (Thành 16/12) cửa bắt đầu hé: tiếng cửa như lúc mở cửa thật, ánh xanh nhẹ ở khe cửa
	local sound = doorSoundOf(node)
	local audio = controllers.Audio
	if sound and audio and audio.PlayAt then
		audio.PlayAt(sound, closed.Position)
	end
	addGlow(node, pivot)
	local angle = -(huong :: number) * math.rad(Config.Scare.AjarDegrees)
	local value = Instance.new("NumberValue")
	value.Changed:Connect(function(a: number)
		if ajarClosed[node] == closed and node:GetAttribute("Open") == false then
			node:PivotTo(rotateAbout(closed, pivot, angle * a))
		end
	end)
	local tween = TweenService:Create(value, TweenInfo.new(AJAR_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { Value = 1 })
	tween.Completed:Connect(function()
		value:Destroy()
	end)
	tween:Play()
end

-- Sột soạt, thở sau gáy, bước chân đi theo (13/12) ---------------------------

local breathBusy = false
local followBusy = false

local function hasAsset(id: string): boolean
	local def = AudioDefs.Sounds[id]
	if def == nil then
		return false
	end
	local asset = def.Asset
	if type(asset) == "table" then
		return #asset > 0
	end
	return asset ~= ""
end

-- Tiếng đập khi ma hiện: Hu_Stinger, chưa có file thì dùng tạm âm bị dí
-- preferred: id âm riêng của cảnh (vd Hu_ThoHienMa), chưa có file thì lùi về Hu_Stinger
local function stinger(preferred: string?)
	local audio = controllers.Audio
	if preferred and hasAsset(preferred) and audio and audio.PlayStinger then
		audio.PlayStinger(preferred) -- đã tải sẵn lúc vào game (ScareFx.Start): kêu ngay lúc ma hiện
		return
	end
	play2D(if hasAsset("Hu_Stinger") then "Hu_Stinger" else STINGER)
end

local function flat(v: Vector3): Vector3?
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-3 then f.Unit else nil
end

local function angleBetween(a: Vector3, b: Vector3): number
	return math.deg(math.acos(math.clamp(a:Dot(b), -1, 1)))
end

local function localRoot(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function worldParams(): RaycastParams
	local ignore: { Instance } = {}
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(ignore, other.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return params
end

local function floorAt(pos: Vector3): Vector3?
	local hit = workspace:Raycast(pos + Vector3.new(0, 2, 0), Vector3.new(0, -14, 0), worldParams())
	return if hit then hit.Position else nil
end

-- Part vô hình cục bộ để gắn âm 3D di chuyển được (tiếng chạy xa dần, tiếng thở sau gáy)
local function emitterAt(pos: Vector3): BasePart
	local part = Instance.new("Part")
	part.Name = "ScareEmitter"
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Position = pos
	part.Parent = workspace
	return part
end

local function attach(id: string, part: BasePart): any
	local audio = controllers.Audio
	return if audio and audio.Attach then audio.Attach(id, part) else nil
end

-- Tắt âm nền (khoảng lặng trước cú hù); trả về hàm bật lại, gọi nhiều lần cũng chỉ bật một lần
local function muteAmbience(): () -> ()
	local audio = controllers.Audio
	if not (audio and audio.SetGroupVolume and audio.GetGroupVolume) then
		return function() end
	end
	local before = audio.GetGroupVolume("Ambience")
	audio.SetGroupVolume("Ambience", 0)
	local restored = false
	return function()
		if not restored then
			restored = true
			audio.SetGroupVolume("Ambience", before)
		end
	end
end

-- Ma hiện chớp nhoáng (thở sau gáy): đứng yên nhìn người chơi, giật mình, BreathShowSeconds rồi tan
local function flashGhost(feet: Vector3)
	waitReady()
	local base = template()
	local camera = workspace.CurrentCamera
	if base == nil or camera == nil then
		return
	end
	local cam = camera.CFrame.Position
	local spot = CFrame.lookAt(feet, Vector3.new(cam.X, feet.Y, cam.Z))
	local model = base:Clone()
	prepare(model)
	place(model, spot)
	ghostLook(model)
	model.Parent = workspace
	RunService.Heartbeat:Wait() -- cho khớp đặt part đúng chỗ rồi mới tính dáng
	local stopPose = standPose(model)
	if not waitInView(model, Config.Scare.BreathSeenWaitSeconds) then
		stopPose()
		model:Destroy()
		return
	end
	local voice = feet + Vector3.new(0, 4, 0)
	stinger("Hu_ThoHienMa")
	playAt("Hu_MaGao", voice)
	shake(0.45, 3)
	task.delay(Config.Scare.BreathShowSeconds, function()
		stopPose()
		fadeAndDestroy(model, 0.12)
		playAt("Hu_MaBienMat", voice)
	end)
end

local function scareRustle(pos: Vector3, variant: string?)
	local c = Config.Scare
	local root = localRoot()
	if variant == "Snap" then
		playAt("Hu_GayCanh", pos)
		task.wait(c.RustleSnapPause)
		playAt("Hu_SotSoat", pos)
		-- chạy xa dần, hướng ra xa người chơi
		local away = (if root then flat(pos - root.Position) else nil) or Vector3.xAxis
		local part = emitterAt(pos)
		attach("Hu_ChayLaKho", part)
		local info = TweenInfo.new(c.RustleRunSeconds, Enum.EasingStyle.Linear)
		TweenService:Create(part, info, { Position = pos + away * c.RustleRunAway }):Play()
		task.delay(c.RustleRunSeconds + 1.5, function()
			part:Destroy()
		end)
	else
		-- lướt qua: hai tiếng sột soạt nối nhau, dịch ngang so với người chơi
		local side = (if root then flat((pos - root.Position):Cross(Vector3.yAxis)) else nil) or Vector3.xAxis
		playAt("Hu_SotSoat", pos)
		task.wait(0.7 + math.random() * 0.4)
		playAt("Hu_SotSoat", pos + side * 4)
	end
end

local function scareBreath(variant: string)
	local camera = workspace.CurrentCamera
	if breathBusy or camera == nil then
		return
	end
	local start = flat(camera.CFrame.LookVector)
	if start == nil then
		return
	end
	local forward: Vector3 = start
	breathBusy = true
	local c = Config.Scare
	local part = emitterAt(camera.CFrame.Position)
	local breath = attach("Hu_ThoSauGay", part)
	if breath then
		breath:SetVolume(0.15)
	end
	local began = os.clock()
	local phase = "Wait" -- Wait → Turned (đã quay lại) → Done
	local turnedAt = 0
	local unmute: (() -> ())? = nil
	local conn: RBXScriptConnection? = nil
	local finished = false
	local function finish()
		if finished then
			return
		end
		finished = true
		if conn then
			conn:Disconnect()
		end
		if unmute then
			unmute()
		end
		task.delay(1.2, function()
			part:Destroy()
		end)
		breathBusy = false
	end
	conn = RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local cf = camera.CFrame
		part.CFrame = cf * CFrame.new(0, -0.3, 1.4) -- sau đầu (camera nhìn về -Z)
		local look = flat(cf.LookVector) or forward
		local angle = angleBetween(look, forward)
		if phase == "Wait" then
			if breath then
				breath:SetVolume(0.15 + 0.85 * math.clamp((now - began) / c.BreathRampSeconds, 0, 1))
			end
			if angle >= c.BreathTurnAngle then
				phase = "Turned"
				turnedAt = now
				if breath then
					breath:Stop(0.05)
				end
				if variant == "Behind" then
					local feet = floorAt(cf.Position - forward * c.BreathBehindDistance)
					if feet then
						task.spawn(flashGhost, feet)
					end
					finish()
				else
					-- sau lưng trống: tắt hết âm nền, im lặng
					unmute = muteAmbience()
					if variant ~= "Front" then
						task.delay(c.BreathSilenceSeconds, finish)
					end
				end
			elseif now - began >= c.BreathWindowSeconds then
				phase = "Done"
				if breath then
					breath:Stop(1)
				end
				playAt("Hu_ThiThamGan", part.Position)
				finish()
			end
		elseif phase == "Turned" and variant == "Front" then
			if angle <= c.BreathBackAngle then
				-- quay lên trước: ma đứng ngay trước mặt (gần hơn nếu có tường)
				phase = "Done"
				local dist = c.BreathFrontDistance
				local hit = workspace:Raycast(cf.Position, forward * (dist + 0.5), worldParams())
				if hit then
					dist = math.max(hit.Distance - 0.8, 1.6)
				end
				if unmute then
					unmute()
				end
				local feet = floorAt(cf.Position + forward * dist)
				if feet then
					task.spawn(flashGhost, feet)
				end
				finish()
			elseif now - turnedAt >= c.BreathFrontWaitSeconds then
				phase = "Done"
				finish()
			end
		end
	end)
end

local function scareFollow()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = localRoot()
	local camera = workspace.CurrentCamera
	if followBusy or humanoid == nil or root == nil or camera == nil then
		return
	end
	followBusy = true
	local c = Config.Scare
	local began = os.clock()
	local last = root.Position
	local walked = 0
	local moving = false
	local silenced = false -- quay nhìn về phía tiếng bước: im ngay, kể cả bước đã hẹn
	local back: Vector3 = flat(-root.CFrame.LookVector) or Vector3.zAxis
	local conn: RBXScriptConnection? = nil
	local finished = false
	local function finish()
		if finished then
			return
		end
		finished = true
		if conn then
			conn:Disconnect()
		end
		followBusy = false
	end
	local function stepBehind()
		local r = localRoot()
		if silenced or r == nil then
			return
		end
		local dist = c.FollowDistance
		local hit = workspace:Raycast(r.Position, back * dist, worldParams())
		if hit then
			dist = math.max(hit.Distance - 0.8, 1.5)
		end
		playAt("Hu_BuocTheo", r.Position + back * dist - Vector3.new(0, 2.5, 0))
	end
	conn = RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local r = localRoot()
		if r == nil or (humanoid :: Humanoid).Health <= 0 then
			finish()
			return
		end
		local pos = r.Position
		local moved = Vector3.new(pos.X - last.X, 0, pos.Z - last.Z).Magnitude
		last = pos
		local dir = flat((humanoid :: Humanoid).MoveDirection)
		if dir then
			back = -dir
			moving = true
			walked += moved
			if walked >= c.FollowStride then
				walked = 0
				task.delay(c.FollowLag, stepBehind)
			end
		elseif moving then
			-- vừa dừng: nó bước thêm một bước rồi mới dừng
			moving = false
			walked = 0
			task.delay(c.FollowStopLag, stepBehind)
			if now - began >= c.FollowSeconds then
				task.delay(c.FollowStopLag + 0.1, finish)
			end
		end
		local look = flat(camera.CFrame.LookVector)
		if look and look:Dot(back) > 0.6 then
			silenced = true
			finish()
		elseif now - began >= c.FollowMaxSeconds then
			finish()
		end
	end)
end

-- Chạy cảnh hù ngay trên máy này (thử / xem model). hold: giữ quái bấy nhiêu giây thay cho ShowSeconds
function ScareFx.Play(kind: string, arg: any, hold: number?, extra: any?)
	if kind == "Door" and typeof(arg) == "CFrame" then
		if extra == "Stand" then
			task.spawn(scareDoorStand, arg, hold) -- chờ người chơi nhìn tới, không giữ chỗ gọi
		else
			scareDoor(arg, hold, extra == "Turn")
		end
	elseif kind == "Mirror" and typeof(arg) == "Instance" and arg:IsA("BasePart") then
		scareMirror(arg, hold, if typeof(extra) == "Instance" then extra else nil)
	elseif kind == "Rustle" and typeof(arg) == "Vector3" then
		task.spawn(scareRustle, arg, if type(extra) == "string" then extra else nil)
	elseif kind == "Breath" then
		scareBreath(if type(arg) == "string" then arg else "Behind")
	elseif kind == "Follow" then
		scareFollow()
	end
end

-- Bóng người đen đặc đứng yên quay mặt về người chơi (TaskScareFx), chỉ máy này thấy. Phủ đen hẳn da và mặt của
-- model nên không lộ máu. Yield một nhịp Heartbeat; trả về hàm xoá bóng, nil nếu chưa có model
function ScareFx.Silhouette(feet: Vector3): (() -> ())?
	waitReady()
	local base = template()
	local camera = workspace.CurrentCamera
	if base == nil or camera == nil then
		return nil
	end
	local model = base:Clone()
	prepare(model)
	for _, d in model:GetDescendants() do
		if d:IsA("SurfaceAppearance") then
			d.Color = Color3.new() -- máy để đồ hoạ thấp không vẽ Highlight thì da vẫn đen
		end
	end
	local fill = Instance.new("Highlight")
	fill.Adornee = model
	fill.FillColor = Color3.new()
	fill.FillTransparency = 0
	fill.OutlineTransparency = 1
	fill.DepthMode = Enum.HighlightDepthMode.Occluded
	fill.Parent = model
	local cam = camera.CFrame.Position
	place(model, CFrame.lookAt(feet, Vector3.new(cam.X, feet.Y, cam.Z)))
	model.Parent = workspace
	RunService.Heartbeat:Wait() -- cho khớp đặt part đúng chỗ rồi mới tính dáng
	local stopPose = standPose(model)
	return function()
		stopPose()
		model:Destroy()
	end
end

-- Ma thật (không phải bóng đen) đứng yên ở `feet`, đầu nhìn theo camera; `at`: hướng quay người, không có thì quay về
-- người chơi. Không kèm âm. Yield một nhịp Heartbeat; trả về model và hàm làm tan (giây), nil nếu chưa có model
function ScareFx.Ghost(feet: Vector3, at: CFrame?): { model: Model, hide: (fade: number?) -> () }?
	waitReady()
	local base = template()
	local camera = workspace.CurrentCamera
	if base == nil or camera == nil then
		return nil
	end
	local model = base:Clone()
	prepare(model)
	local cam = camera.CFrame.Position
	place(model, at or CFrame.lookAt(feet, Vector3.new(cam.X, feet.Y, cam.Z)))
	ghostLook(model)
	model.Parent = workspace
	RunService.Heartbeat:Wait() -- cho khớp đặt part đúng chỗ rồi mới tính dáng
	local stopPose = standPose(model)
	return {
		model = model,
		hide = function(fade: number?)
			stopPose()
			if fade and fade > 0 then
				fadeAndDestroy(model, fade)
			else
				model:Destroy()
			end
		end,
	}
end

function ScareFx.Ajar(leaf: Instance, open: boolean)
	setAjar(leaf, open)
end

function ScareFx.Init(c: { [string]: any })
	controllers = c
end

function ScareFx.Start()
	Net.OnClient("Fx", function(kind: any, scareKind: any, arg: any, extra: any)
		if kind ~= "Scare" then
			return
		end
		if scareKind == "Ajar" then
			if typeof(arg) == "Instance" then
				setAjar(arg, extra == true)
			end
			return
		end
		ScareFx.Play(scareKind, arg, nil, extra)
	end)
	task.spawn(preload)
	local audio = controllers.Audio
	if audio and audio.WarmStinger and hasAsset("Hu_ThoHienMa") then
		audio.WarmStinger("Hu_ThoHienMa")
	end
end

return ScareFx
