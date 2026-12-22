--!strict
-- Bé gái khóc, phía client (K5, Sinh 22/12). Server CryingGirlService đặt Part vô hình tag CryGirl ở góc phòng;
-- máy nào thấy Part đó thì tự dựng model ReplicatedStorage/ScareModels/CryGirl và cho cử động.
--   Mood "Cry": ngồi gục đầu nấc, tiếng khóc 3D. Mood "Quiet": nín, ngẩng lên; người bấm E (Caller) thấy câu thoại.
--   Người bấm quay camera khỏi bé quá TurnDegrees: bé hiện ngay trước mặt và vồ, không có nhịp chuẩn bị. Góc quay
--   tính tại máy này để không trễ mạng; server tự kiểm lại để trừ sanity và gửi Fx "CryGirl" nếu máy này bỏ lỡ.
-- Đêm đó đã bị vồ (Attribute CryGirlDone trên Player) thì máy này không dựng bé, không phát tiếng, không hiện nút E.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local CryGirlDefs = require(ReplicatedStorage.Shared.Defs.CryGirlDefs)
local CryGirlRig = require(ReplicatedStorage.Shared.Util.CryGirlRig)
local Net = require(ReplicatedStorage.Shared.Net)

local CryingGirlFx = {}

local TAG = "CryGirl"
local DONE = "CryGirlDone"
local CRY_SOUND = "Hu_BeKhoc"
local SCARE_SOUND = "Hu_ThoHienMa"
local FLIP = CFrame.Angles(0, math.pi, 0) -- hệ của bé nhìn về +Z, CFrame của Roblox nhìn về -Z
local STEP_NAME = "CryingGirlLunge"
local HEAD_IN_LUNGE = CryGirlRig.Joints(CryGirlDefs.Poses.Lunge, CryGirlRig.Still).Head * Vector3.new(0, 0.45, 0.3)

type Piece = { part: BasePart, joint: string, offset: CFrame, poses: { [string]: CFrame }?, show: string? }
type Girl = { model: Model, root: BasePart, pieces: { Piece }, parts: { BasePart }, frames: { CFrame } }
type Seat = { anchor: BasePart, girl: Girl, voice: any, quietAt: number?, base: CFrame }

local player = Players.LocalPlayer
local controllers: { [string]: any } = {}
local seats: { [Instance]: Seat } = {}
local lunged: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local lunging = false
local gui: ScreenGui
local line: TextLabel
local black: Frame
local lineToken = 0

-- Model ---------------------------------------------------------------------

local function build(): Girl?
	local folder = ReplicatedStorage:FindFirstChild("ScareModels")
	local template = folder and folder:FindFirstChild(CryGirlDefs.ModelName)
	if not (template and template:IsA("Model")) then
		warn("[CryingGirlFx] Thiếu ReplicatedStorage/ScareModels/CryGirl: chạy Tools/BuildCryGirl trong Studio")
		return nil
	end
	local model = template:Clone()
	local girl: Girl = { model = model, root = model.PrimaryPart :: BasePart, pieces = {}, parts = {}, frames = {} }
	for _, part in model:GetChildren() do
		local joint = part:GetAttribute("Joint")
		if part:IsA("BasePart") and type(joint) == "string" then
			local poses: { [string]: CFrame }? = nil
			if part:GetAttribute("OffsetCry") ~= nil then
				local map: { [string]: CFrame } = {}
				for _, name in CryGirlDefs.PoseNames do
					map[name] = part:GetAttribute("Offset" .. name) :: CFrame
				end
				poses = map
			end
			table.insert(girl.pieces, {
				part = part,
				joint = joint,
				offset = part:GetAttribute("Offset") :: CFrame,
				poses = poses,
				show = part:GetAttribute("Show") :: string?,
			})
			table.insert(girl.parts, part)
		end
	end
	return girl
end

local function show(girl: Girl, pose: CryGirlDefs.PoseName)
	local shown = CryGirlDefs.Shows[pose]
	for _, piece in girl.pieces do
		if piece.show then
			piece.part.Transparency = if shown[piece.show] then 0 else 1
		end
	end
end

-- Đặt mọi part: base là chỗ đứng trên sàn (nhìn về -Z), chuyển dáng từ `from` sang `to` theo alpha
local function pose(girl: Girl, base: CFrame, from: CryGirlDefs.PoseName, to: CryGirlDefs.PoseName, alpha: number, motion: CryGirlRig.Motion)
	local blended = CryGirlRig.Blend(CryGirlDefs.Poses[from], CryGirlDefs.Poses[to], alpha)
	local joints = CryGirlRig.Joints(blended, motion)
	local world = base * FLIP
	for name, joint in joints do
		joints[name] = world * joint
	end
	for i, piece in girl.pieces do
		local offset = piece.offset
		local poses = piece.poses
		if poses then
			offset = if alpha >= 1 then poses[to] elseif alpha <= 0 then poses[from] else poses[from]:Lerp(poses[to], alpha)
		end
		girl.frames[i] = joints[piece.joint] * offset
	end
	workspace:BulkMoveTo(girl.parts, girl.frames, Enum.BulkMoveMode.FireCFrameChanged)
	girl.root.CFrame = base * CFrame.new(0, 1, 0)
end

-- Màn hình --------------------------------------------------------------------

local function buildGui()
	gui = Instance.new("ScreenGui")
	gui.Name = "CryingGirl"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 40

	line = Instance.new("TextLabel")
	line.Name = "Line"
	line.AnchorPoint = Vector2.new(0.5, 1)
	line.Position = UDim2.fromScale(0.5, 0.78)
	line.Size = UDim2.new(0.9, 0, 0, 60)
	line.BackgroundTransparency = 1
	line.FontFace = Font.new("rbxasset://fonts/families/SpecialElite.json")
	line.TextSize = 28
	line.TextWrapped = true
	line.TextColor3 = Color3.new(1, 1, 1)
	line.TextStrokeColor3 = Color3.new(0, 0, 0)
	line.TextTransparency = 1
	line.TextStrokeTransparency = 1
	line.Parent = gui

	black = Instance.new("Frame")
	black.Name = "Black"
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BorderSizePixel = 0
	black.BackgroundTransparency = 1
	black.Parent = gui

	gui.Parent = player:WaitForChild("PlayerGui")
end

local function fadeLine(transparency: number, seconds: number)
	TweenService:Create(line, TweenInfo.new(seconds), { TextTransparency = transparency, TextStrokeTransparency = transparency }):Play()
end

local function say(text: string)
	local c = Config.CryingGirl
	lineToken += 1
	local token = lineToken
	line.Text = text
	fadeLine(0, c.LineFadeSeconds)
	task.delay(c.LineSeconds, function()
		if token == lineToken then
			fadeLine(1, c.LineFadeSeconds)
		end
	end)
end

local function hideLine()
	lineToken += 1
	fadeLine(1, 0)
end

-- Bé ngồi trong góc ------------------------------------------------------------

local function stopVoice(seat: Seat)
	local voice = seat.voice
	seat.voice = nil
	if voice then
		pcall(function()
			voice:Stop(0.12)
		end)
	end
end

local function removeSeat(anchor: Instance)
	local seat = seats[anchor]
	if seat == nil then
		return
	end
	seats[anchor] = nil
	stopVoice(seat)
	seat.girl.model:Destroy()
end

local function onMood(seat: Seat)
	if seat.quietAt or seat.anchor:GetAttribute("Mood") ~= "Quiet" then
		return
	end
	seat.quietAt = os.clock()
	stopVoice(seat)
	show(seat.girl, "Quiet")
	if seat.anchor:GetAttribute("Caller") == player.UserId then
		say(Config.CryingGirl.Line)
	end
end

local function addSeat(anchor: Instance)
	if not anchor:IsA("BasePart") or not anchor:IsDescendantOf(workspace) or seats[anchor] or lunged[anchor] then
		return
	end
	if player:GetAttribute(DONE) then
		anchor:SetAttribute("InteractDisabled", true) -- chỉ máy này: ẩn nút E, người khác vẫn bấm được
		return
	end
	local girl = build()
	if girl == nil then
		return
	end
	local base = anchor.CFrame * CFrame.new(0, -anchor.Size.Y / 2, 0)
	local seat: Seat = { anchor = anchor, girl = girl, voice = nil, quietAt = nil, base = base }
	seats[anchor] = seat
	show(girl, "Cry")
	pose(girl, base, "Cry", "Cry", 1, CryGirlRig.Still)
	girl.model.Parent = workspace
	if anchor:GetAttribute("Mood") == "Cry" then
		local audio = controllers.Audio
		seat.voice = if audio and audio.Attach then audio.Attach(CRY_SOUND, girl.root) else nil
	end
	anchor:GetAttributeChangedSignal("Mood"):Connect(function()
		if seats[anchor] == seat then
			onMood(seat)
		end
	end)
	onMood(seat)
end

-- Cú vồ -------------------------------------------------------------------------

local function finishLunge(girl: Girl)
	local c = Config.CryingGirl
	RunService:UnbindFromRenderStep(STEP_NAME)
	girl.model:Destroy()
	black.BackgroundTransparency = 0
	task.delay(c.BlackSeconds, function()
		lunging = false
		TweenService:Create(black, TweenInfo.new(c.BlackFadeSeconds), { BackgroundTransparency = 1 }):Play()
	end)
end

local function lunge(anchor: Instance)
	if lunged[anchor] or lunging then
		return
	end
	lunged[anchor] = true
	removeSeat(anchor)
	local girl = build()
	if girl == nil then
		return
	end
	lunging = true
	hideLine()
	local c = Config.CryingGirl
	show(girl, "Lunge")
	local glow = Instance.new("PointLight") -- đủ thấy mặt khi người chơi tắt đèn pin
	glow.Color = Color3.fromRGB(190, 205, 200)
	glow.Brightness = 1.1
	glow.Range = 6
	glow.Shadows = false
	glow.Parent = girl.root

	local audio = controllers.Audio
	if audio and audio.PlayStinger then
		audio.PlayStinger(SCARE_SOUND)
	end

	local began = os.clock()
	local function step()
		local camera = workspace.CurrentCamera
		local t = os.clock() - began
		if camera == nil or t >= c.LungeSeconds + c.HoldSeconds then
			finishLunge(girl)
			return
		end
		local k = math.clamp(t / c.LungeSeconds, 0, 1)
		local distance = c.LungeFrom + (c.LungeTo - c.LungeFrom) * k * k
		local eye = camera.CFrame
		local jerk = math.sin(t * 31) * math.sin(t * 7.3) * 0.13 + math.sin(t * 53) * 0.035
		-- Bé luôn nhìn vào camera, đầu ngang tầm mắt; bám theo cả khi người chơi vẫn đang quay
		local base = eye * CFrame.new(0, 0, -distance) * CFrame.new(-HEAD_IN_LUNGE) * FLIP:Inverse()
		pose(girl, base, "Lunge", "Lunge", 1, {
			Sob = 0,
			Jerk = jerk,
			FlailL = math.sin(t * 23 - 1) * 0.16,
			FlailR = math.sin(t * 23 + 1) * 0.16,
		})
		girl.root.CFrame = eye * CFrame.new(0, 0.3, -0.3)
		local fade = c.ShakeDegrees * math.clamp((c.LungeSeconds + c.HoldSeconds - t) / 0.25, 0, 1)
		camera.CFrame = eye * CFrame.Angles(math.rad(math.sin(t * 29) * fade * 0.6), math.rad(math.sin(t * 23) * fade), math.rad(math.sin(t * 17) * fade * 0.5))
	end
	step()
	if lunging then
		girl.model.Parent = workspace
		RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Camera.Value + 3, step)
	end
end

local function flat(v: Vector3): Vector3?
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-3 then f.Unit else nil
end

local function turnedAway(camera: Camera, position: Vector3): boolean
	local look = flat(camera.CFrame.LookVector)
	local toGirl = flat(position - camera.CFrame.Position)
	return look ~= nil and toGirl ~= nil and look:Dot(toGirl) < math.cos(math.rad(Config.CryingGirl.TurnDegrees))
end

local function canBeScared(): boolean
	local chased = player:GetAttribute("ChasedBy")
	return player:GetAttribute("State") == "Alive" and (chased == nil or chased == "")
end

local function render()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local c = Config.CryingGirl
	local now = os.clock()
	for anchor, seat in seats do
		local quietAt = seat.quietAt
		if quietAt and anchor:GetAttribute("Caller") == player.UserId and canBeScared() and turnedAway(camera, seat.anchor.Position) then
			lunge(anchor)
			return
		end
		if (camera.CFrame.Position - seat.anchor.Position).Magnitude > c.DrawRange then
			continue
		end
		if quietAt then
			local alpha = math.clamp((now - quietAt) / c.QuietBlendSeconds, 0, 1)
			if alpha < 1 or seat.girl.model:GetAttribute("Settled") ~= true then
				pose(seat.girl, seat.base, "Cry", "Quiet", TweenService:GetValue(alpha, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), CryGirlRig.Still)
				seat.girl.model:SetAttribute("Settled", alpha >= 1)
			end
		else
			local sob = math.sin(now * 9) * 0.022 * (0.6 + 0.4 * math.sin(now * 1.3))
			pose(seat.girl, seat.base, "Cry", "Cry", 1, { Sob = sob, Jerk = 0, FlailL = 0, FlailR = 0 })
		end
	end
end

function CryingGirlFx.Init(c: { [string]: any })
	controllers = c
end

function CryingGirlFx.Start()
	buildGui()
	local audio = controllers.Audio
	if audio and audio.WarmStinger then
		audio.WarmStinger(SCARE_SOUND)
	end
	Net.OnClient("Fx", function(kind: any, anchor: any)
		if kind == "CryGirl" and typeof(anchor) == "Instance" then
			lunge(anchor)
		end
	end)
	for _, anchor in CollectionService:GetTagged(TAG) do
		addSeat(anchor)
	end
	player:GetAttributeChangedSignal(DONE):Connect(function()
		for _, anchor in CollectionService:GetTagged(TAG) do
			if player:GetAttribute(DONE) then
				removeSeat(anchor)
				anchor:SetAttribute("InteractDisabled", true)
			else -- đêm mới hoặc lệnh debug
				if anchor:GetAttribute("Mood") == "Cry" then
					anchor:SetAttribute("InteractDisabled", nil)
				end
				addSeat(anchor)
			end
		end
	end)
	CollectionService:GetInstanceAddedSignal(TAG):Connect(addSeat)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(removeSeat)
	RunService.RenderStepped:Connect(render)
end

return CryingGirlFx
