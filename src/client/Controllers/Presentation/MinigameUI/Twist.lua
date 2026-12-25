--!strict
-- Controllers/Presentation/MinigameUI/Twist (cụm K7 Trình bày, phía client)
-- Mini game Vặn (MG1) · Khoá vòi ở nhà vệ sinh. Mỗi vòi là một node, mỗi lần tương tác vặn một vòi.
--   Panel lớn giữa phía dưới màn hình. Bên trái: ống nước, tay van, vòng tiến độ quanh tay van, giọt nước rơi
--   thưa dần. Bên phải: biểu tượng xoay kèm chữ "Turn the tap" và chấm vòi đã khoá của task; tiến độ chỉ hiện ở vòng.
--   Luật (bản web đã duyệt): giữ chuột trái và kéo vòng quanh tay van theo chiều kim đồng hồ đủ 1,5 vòng;
--   tốc độ quay tối đa 270°/giây nên nhanh nhất 2 giây (khớp Config.Task.Minigame.MinSeconds.MG1).
--   Kéo ngược chiều không cộng, tay van rung và gợi ý nháy, không phạt.
--   Thoát (Q hoặc di chuyển) gửi "Fail" cho server và giữ số vòng đã vặn của vòi đó ở client cho lần sau.
--   Server huỷ (quái tới gần, đi xa, quá giờ) thì panel đóng với thông báo bị gián đoạn.
--
-- Nối với server: InteractionService ghi InteractMinigame = "MG1" và InteractId lên Player thì panel mở;
-- vặn đủ thì chờ tới InteractEnd rồi báo "Done" qua controller Minigame (K3). Controller Minigame bỏ qua MG1
-- vì giao diện này đã nhận (Minigame.Claim).
-- Bản chơi thử không cần server: lệnh chat /van (mở hoặc đóng), /van quai (giả lập quái tới gần).
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Defs = require(ReplicatedStorage.Shared.Defs)
local BuildingNames = require(script.Parent.Parent.HUD.BuildingNames) -- tên toà hiển thị (tiếng Anh)
local Util = require(script.Parent.Util)
local Audio = require(script.Parent.Parent.Audio)

local corner = Util.corner
local plainFrame = Util.plainFrame
local tween = Util.tween

local player = Players.LocalPlayer

local Twist = {}

local KIND = "MG1"
local SQUEAK_ID = "Mot_VanVoi" -- AudioDefs: tiếng kẽo kẹt lặp khi đang xoay
local SQUEAK_IDLE = 0.12 -- giây không xoay thì tắt tiếng
local SQUEAK_FADE = 0.08

-- Số luật (bản web đã duyệt). Khi nhóm thống nhất thì chuyển vào Config.Task.Minigame
local RULES = {
	NeedDegrees = 540, -- 1,5 vòng
	MaxDegreesPerSecond = 270,
	BackwardDegrees = 2, -- kéo ngược quá bấy nhiêu độ trong một frame thì rung
	DropEvery = { From = 0.25, To = 1.85 }, -- giây giữa hai giọt, thưa dần theo tiến độ
}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- van_mg_panel_lg 1120×600, co giãn bằng 9-slice cho vừa nội dung
	PanelSlice = Rect.new(24, 24, 1096, 576), -- giữ nguyên 4 góc bo 12 px (24 px trên ảnh 2x)
	WheelImage = "rbxassetid://124517857586346", -- van_valve_wheel 280×280
	ShineImage = "rbxassetid://87572221037584", -- van_valve_shine 280×280, nằm yên trên tay van
	RingImage = "rbxassetid://105399516452590", -- mg_ring 320×320 trắng, code tô màu
	HintImage = "rbxassetid://110465371294396", -- mg_hint_rotate 80×80 trắng
	PipeImage = "rbxassetid://106006327258709", -- mg1_pipe 460×472, phủ cả khu vẽ bên trái
	DropImage = "rbxassetid://84915967284941", -- mg1_drop 24×32 trắng
	AnchorPoint = Vector2.new(0.5, 1),
	ScreenPoint = Vector2.new(0.5, 1),
	Offset = Vector2.new(0, -150), -- nằm trên hàng ô vật phẩm, giống Canh nhịp
	MinScale = 0.5,
	Scale = 1,
	Size = Vector2.new(450, 355), -- khu vẽ 288 + cột bên phải 120 + lề
	-- Khu vẽ bên trái = ảnh ống nước 230×236 phóng to ×1,25. Tâm tay van ở (115, 92) của ảnh ống,
	-- miệng vòi ở (115, 198); các số dưới đã nhân 1,25 và cộng gốc khu vẽ (14, 46)
	Pipe = { X = 14, Y = 46, W = 288, H = 295 },
	Center = Vector2.new(158, 161),
	Wheel = 175,
	Ring = 200,
	Spout = Vector2.new(158, 294), -- miệng vòi, chỗ giọt nước bắt đầu rơi
	Drop = Vector2.new(15, 20),
	DropFall = 40,
	DropSeconds = 0.7,
	Side = { X = 316, Y = 150, W = 120 }, -- biểu tượng xoay + "Turn the tap", dưới là chấm vòi
	RingColor = Color3.fromRGB(255, 170, 40),
	DoneColor = Color3.fromRGB(63, 207, 90),
	TrackTransparency = 0.9,
	WaterColor = Color3.fromRGB(159, 212, 255),
	TextColor = Color3.fromRGB(241, 241, 238),
	OkColor = Color3.fromRGB(157, 255, 180),
	AlertColor = Color3.fromRGB(255, 138, 122),
	Muted = 0.4,
	Font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	KeyFont = Enum.Font.GothamBold,
	TextSize = 14,
	ToastSeconds = 1.6,
	Demo = true,
}

local root: Frame
local scale: UIScale -- scale thật = fitScale × pop (xem Lockpick)
local fitScale: UIScale -- addScaled ghi vào đây; render không được ghi đè
local toastHolder: Frame
local toast: TextLabel
local cardStroke: UIStroke
local doing: TextLabel
local stage: TextButton
local holder: Frame
local holderScale: UIScale
local wheel: ImageLabel
local fills: { { image: ImageLabel, gradient: UIGradient, from: number, to: number } } = {}
local hint: ImageLabel
local valveRow: Frame
local valveDots: { Frame } = {}
local drops: { ImageLabel } = {}
local dropNext = 1

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local turned = 0
local wheelAngle = 0
local dragging = false
local lastAngle = 0
local pointer: Vector2? = nil
local finishing = false
local dropTimer = 0
local shakeUntil = 0
local toastUntil = 0
local kept: { [string]: number } = {} -- số độ đã vặn của từng vòi khi thoát giữa chừng
local valveDone = 0 -- số vòi đã khoá của task (không tính vòi đang vặn)
local valveMax = 0
local demoValve = 0
local humanoid: Humanoid? = nil
local controllers: { [string]: any } = {}
local squeak: Audio.Handle? = nil
local lastTurnAt = 0

local function stopSqueak()
	if squeak then
		squeak:Stop(SQUEAK_FADE)
		squeak = nil
	end
end

local function label(name: string, parent: Instance, size: number?): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.FontFace = LOOK.Font
	t.TextSize = size or LOOK.TextSize
	t.TextColor3 = LOOK.TextColor
	t.TextStrokeTransparency = 0.6
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.RichText = true
	t.Parent = parent
	return t
end

local function keyChip(text: string, parent: Instance, position: UDim2, width: number): Frame
	local chip = Instance.new("Frame")
	chip.Name = "Key"
	chip.Size = UDim2.fromOffset(width, 18)
	chip.Position = position
	chip.BackgroundColor3 = Color3.new(0, 0, 0)
	chip.BackgroundTransparency = 0.4
	chip.Parent = parent
	corner(chip, 4)
	local border = Instance.new("UIStroke")
	border.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	border.Color = LOOK.TextColor
	border.Transparency = 0.5
	border.Parent = chip
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.Font = LOOK.KeyFont
	t.TextSize = 11
	t.TextColor3 = LOOK.TextColor
	t.Text = text
	t.Parent = chip
	return chip
end

local function image(name: string, id: string, parent: Instance, size: Vector2): ImageLabel
	local img = Instance.new("ImageLabel")
	img.Name = name
	img.Image = id
	img.BackgroundTransparency = 1
	img.ScaleType = Enum.ScaleType.Fit -- ảnh Figma lệch tỉ lệ chút cũng không méo
	img.Size = UDim2.fromOffset(size.X, size.Y)
	img.Parent = parent
	return img
end

local function centered(inst: GuiObject, at: Vector2)
	inst.AnchorPoint = Vector2.new(0.5, 0.5)
	inst.Position = UDim2.fromOffset(at.X, at.Y)
end

local function showToast(text: string, color: Color3?, now: number)
	toast.Text = text
	toast.TextColor3 = color or LOOK.TextColor
	toastUntil = now + LOOK.ToastSeconds
end

-- Vòng tiến độ: hai nửa vòng, mỗi nửa cắt khung và dùng UIGradient có mép cứng xoay theo góc
local function setRing(p: number)
	local deg = p * 360
	local color = if p >= 1 then LOOK.DoneColor else LOOK.RingColor
	for _, f in fills do
		f.gradient.Rotation = math.clamp(deg, f.from, f.to)
		f.image.ImageColor3 = color
	end
end

local function renderValves()
	valveRow.Visible = valveMax > 0
	local doneCount = valveDone + (if finishing then 1 else 0)
	for i, dot in valveDots do
		dot.Visible = i <= valveMax
		local stroke = dot:FindFirstChildOfClass("UIStroke")
		if i <= doneCount then
			dot.BackgroundTransparency = 0
			dot.BackgroundColor3 = LOOK.DoneColor
			if stroke then
				stroke.Color = LOOK.DoneColor
			end
		else
			dot.BackgroundTransparency = 1
			if stroke then
				stroke.Color = if i == doneCount + 1 then LOOK.RingColor else LOOK.TextColor
			end
		end
	end
end

local function renderStats()
	local p = math.min(1, turned / RULES.NeedDegrees)
	setRing(p)
	wheel.Rotation = wheelAngle
	renderValves()
end

local function setDoing(title: string, where: string)
	doing.Text = string.format('<b>%s</b><font transparency="%.2f"> · %s</font>', title, LOOK.Muted, where)
end

-- Tìm node đang tương tác và dòng task của nó trong NightState để biết tên toà và số vòi đã khoá
local function readTask(id: string)
	valveDone, valveMax = 0, 0
	local title, where = "Shut off the taps", ""
	local node: Instance? = nil
	for _, inst in CollectionService:GetTagged("Interactable") do
		if inst:GetAttribute("InteractId") == id then
			node = inst
			break
		end
	end
	local taskId = node and node:GetAttribute("TaskId")
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	local tasks = nightState and nightState:FindFirstChild("Tasks")
	local state = if tasks and typeof(taskId) == "string" then tasks:FindFirstChild(taskId) else nil
	if state then
		local t = state:GetAttribute("Title")
		if typeof(t) == "string" then
			title = t
		end
		local code = state:GetAttribute("Building")
		if typeof(code) == "string" then
			where = BuildingNames.Get(code)
		end
		local count, countMax = state:GetAttribute("Count"), state:GetAttribute("CountMax")
		if typeof(count) == "number" and typeof(countMax) == "number" then
			valveDone, valveMax = count, countMax
		end
	end
	if valveMax > 0 then
		where = string.format("%s — tap %d/%d", if where ~= "" then where else "Restrooms", math.min(valveDone + 1, valveMax), valveMax)
	end
	setDoing(title, if where ~= "" then where else "turn to shut off")
end

local function report(id: string, result: string)
	local minigame = controllers.Minigame
	if minigame and minigame.Report then
		minigame.Report(id, result)
	end
end

local function endDrag()
	dragging = false
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	endDrag()
	stopSqueak()
	stage.Modal = false
	root.Visible = false
	if message then
		showToast(message, color, now)
	end
end

local function openGame(id: string, isDemo: boolean)
	open = true
	demo = isDemo
	currentId = id
	finishing = false
	dragging = false
	turned = kept[id] or 0
	wheelAngle = turned
	dropTimer = 0
	if isDemo then
		valveDone, valveMax = demoValve, 3
		setDoing("Shut off the taps", string.format("Restrooms — tap %d/3", demoValve + 1))
	else
		readTask(id)
	end
	renderStats()
	root.Visible = true
	scale.Scale = fitScale.Scale * 0.96
	stage.Modal = true -- góc nhìn thứ nhất khoá chuột giữa màn hình; Modal thả chuột ra để kéo
end

-- Người chơi tự thoát: báo server huỷ, giữ số vòng đã vặn
local function quit(now: number)
	if not open or finishing then
		return
	end
	kept[currentId] = turned
	if not demo then
		report(currentId, "Fail")
	end
	close("Left · progress kept", nil, now)
end

local function finish(now: number)
	finishing = true
	endDrag()
	kept[currentId] = nil
	holderScale.Scale = 0.94
	tween(holderScale, 0.3, { Scale = 1 }, 0, Enum.EasingStyle.Back)
	renderStats()
	local total = if valveMax > 0 then valveMax else 0
	local doneNow = valveDone + 1
	if total > 0 and doneNow >= total then
		showToast(string.format("All %d taps shut off", total), LOOK.OkColor, now)
	elseif total > 0 then
		showToast(string.format("Tap %d/%d shut off", doneNow, total), LOOK.OkColor, now)
	else
		showToast("Tap shut off", LOOK.OkColor, now)
	end
	if demo then
		demoValve = (demoValve + 1) % 3
		task.delay(0.9, function()
			close(nil, nil, os.clock())
		end)
		return
	end
	-- Server chỉ nhận "Done" sau InteractEnd (số giây tối thiểu): chờ đủ rồi mới gửi
	local id = currentId
	local finishAt = player:GetAttribute("InteractEnd")
	local wait = if typeof(finishAt) == "number" then finishAt - workspace:GetServerTimeNow() else 0
	task.delay(math.max(wait, 0) + Config.Interaction.MinigameSendDelay, function()
		if player:GetAttribute("InteractId") == id then
			report(id, "Done")
		end
	end)
	-- Server xoá InteractMinigame khi nhận xong; phòng khi trễ thì vẫn đóng panel
	task.delay(math.max(wait, 0) + 0.9, function()
		if open and currentId == id and finishing then
			close(nil, nil, os.clock())
		end
	end)
end

local function monsterNear(now: number)
	if not open or finishing then
		return
	end
	cardStroke.Color = LOOK.AlertColor
	cardStroke.Transparency = 0
	tween(cardStroke, 0.25, { Transparency = 1 }, 0, Enum.EasingStyle.Sine)
	showToast("Something is coming…", LOOK.AlertColor, now)
	kept[currentId] = turned
	task.delay(1, function()
		close("Interrupted · progress kept", LOOK.AlertColor, os.clock())
	end)
end

local function shake(now: number)
	if now < shakeUntil then
		return
	end
	shakeUntil = now + 0.25
	local base = UDim2.fromOffset(LOOK.Center.X, LOOK.Center.Y)
	holder.Position = base + UDim2.fromOffset(-4, 0)
	tween(holder, 0.22, { Position = base }, 0, Enum.EasingStyle.Elastic)
	hint.ImageTransparency = 0.8
	tween(hint, 0.25, { ImageTransparency = 0 })
end

local function spawnDrop()
	local d = drops[dropNext]
	dropNext = dropNext % #drops + 1
	d.Position = UDim2.fromOffset(LOOK.Spout.X, LOOK.Spout.Y)
	d.ImageTransparency = 0.15
	d.Visible = true
	tween(d, LOOK.DropSeconds, {
		Position = UDim2.fromOffset(LOOK.Spout.X, LOOK.Spout.Y + LOOK.DropFall),
		ImageTransparency = 1,
	}, 0, Enum.EasingStyle.Quad)
end

-- Góc của con trỏ quanh tâm tay van (độ, trục y màn hình hướng xuống nên tăng là chiều kim đồng hồ)
local function pointerAngle(): number?
	local p = pointer
	if p == nil then
		return nil
	end
	local c = holder.AbsolutePosition + holder.AbsoluteSize / 2
	local d = p - c
	if d.Magnitude < 4 then
		return nil -- sát tâm thì góc nhảy loạn
	end
	return math.deg(math.atan2(d.Y, d.X))
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Twist", look.Size, Vector2.zero, ctx.gui)
	root.AnchorPoint = look.AnchorPoint
	root.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	root.Visible = false
	scale = Instance.new("UIScale")
	scale.Parent = root
	fitScale = Instance.new("UIScale")
	ctx.addScaled({ frame = root, scale = fitScale, screenPoint = look.ScreenPoint, offset = look.Offset, minScale = look.MinScale, size = look.Scale })

	local panel = image("Panel", look.PanelImage, root, look.Size)
	panel.ScaleType = Enum.ScaleType.Slice
	panel.SliceCenter = look.PanelSlice
	panel.SliceScale = 0.5 -- ảnh vẽ gấp đôi
	cardStroke = Instance.new("UIStroke")
	cardStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	cardStroke.Thickness = 2
	cardStroke.Transparency = 1
	cardStroke.Parent = panel
	corner(panel, 12)

	-- Dải "Đang làm" + [Q] Thoát
	doing = label("Doing", root)
	doing.Position = UDim2.fromOffset(16, 8)
	doing.Size = UDim2.fromOffset(look.Size.X - 110, 22)
	doing.TextTruncate = Enum.TextTruncate.AtEnd
	local exitText = label("ExitText", root, 12)
	exitText.Text = "Exit"
	exitText.TextTransparency = look.Muted
	exitText.TextXAlignment = Enum.TextXAlignment.Right
	exitText.AnchorPoint = Vector2.new(1, 0)
	exitText.Position = UDim2.fromOffset(look.Size.X - 16, 10)
	exitText.Size = UDim2.fromOffset(40, 18)
	keyChip("Q", root, UDim2.fromOffset(look.Size.X - 16 - 40 - 24, 10), 20)
	Util.touchExit(ctx, root, look.Size.X)

	-- Giọt nước nằm dưới ống để chui ra từ miệng vòi
	for i = 1, 4 do
		local d = image("Drop" .. i, look.DropImage, root, look.Drop)
		d.AnchorPoint = Vector2.new(0.5, 0)
		d.ImageColor3 = look.WaterColor
		d.Visible = false
		d.ZIndex = 1
		drops[i] = d
	end
	local pipe = image("Pipe", look.PipeImage, root, Vector2.new(look.Pipe.W, look.Pipe.H))
	pipe.Position = UDim2.fromOffset(look.Pipe.X, look.Pipe.Y)
	pipe.ZIndex = 2

	-- Vòng tiến độ: nền mờ + hai nửa tô màu
	local track = image("RingTrack", look.RingImage, root, Vector2.new(look.Ring, look.Ring))
	centered(track, look.Center)
	track.ImageTransparency = look.TrackTransparency
	track.ZIndex = 3
	local ring = plainFrame("Ring", Vector2.new(look.Ring, look.Ring), Vector2.zero, root)
	centered(ring, look.Center)
	ring.ZIndex = 3
	local half = look.Ring / 2
	for _, side in { { x = half, from = 0, to = 180 }, { x = 0, from = 180, to = 360 } } do
		local clip = plainFrame(if side.x > 0 then "Right" else "Left", Vector2.new(half, look.Ring), Vector2.new(side.x, 0), ring)
		clip.ClipsDescendants = true
		local img = image("Fill", look.RingImage, clip, Vector2.new(look.Ring, look.Ring))
		img.Position = UDim2.fromOffset(-side.x, 0)
		img.ImageColor3 = look.RingColor
		local gradient = Instance.new("UIGradient")
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.499, 0),
			NumberSequenceKeypoint.new(0.5, 1),
			NumberSequenceKeypoint.new(1, 1),
		})
		gradient.Parent = img
		table.insert(fills, { image = img, gradient = gradient, from = side.from, to = side.to })
	end

	-- Tay van quay, lớp bóng sáng đứng yên phía trên
	holder = plainFrame("Valve", Vector2.new(look.Wheel, look.Wheel), Vector2.zero, root)
	centered(holder, look.Center)
	holder.ZIndex = 4
	holderScale = Instance.new("UIScale")
	holderScale.Parent = holder
	wheel = image("Wheel", look.WheelImage, holder, Vector2.new(look.Wheel, look.Wheel))
	local shine = image("Shine", look.ShineImage, holder, Vector2.new(look.Wheel, look.Wheel))
	shine.ZIndex = 2

	-- Vùng bấm kéo: phủ cả vòng tiến độ cho dễ bắt chuột
	stage = Instance.new("TextButton")
	stage.Name = "DragArea"
	stage.Text = ""
	stage.AutoButtonColor = false
	stage.BackgroundTransparency = 1
	stage.Size = UDim2.fromOffset(look.Ring + 40, look.Ring + 40)
	centered(stage, look.Center)
	stage.ZIndex = 5
	stage.Parent = root

	-- Cột bên phải: biểu tượng xoay + "Turn the tap", dưới là chấm vòi đã khoá
	local sx, sy, sw = look.Side.X, look.Side.Y, look.Side.W
	hint = image("Hint", look.HintImage, root, Vector2.new(40, 40))
	hint.Position = UDim2.fromOffset(sx, sy)
	local hintText = label("HintText", root)
	hintText.Text = "Turn the tap"
	hintText.Position = UDim2.fromOffset(sx + 46, sy)
	hintText.Size = UDim2.fromOffset(sw - 46, 40)

	valveRow = plainFrame("Valves", Vector2.new(sw, 16), Vector2.new(sx + 4, sy + 54), root)
	for i = 1, 5 do
		local dot = plainFrame("Dot" .. i, Vector2.new(12, 12), Vector2.new((i - 1) * 20, 2), valveRow)
		dot.BackgroundColor3 = look.DoneColor
		corner(dot, 6)
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = 1.5
		stroke.Transparency = 0.35
		stroke.Parent = dot
		valveDots[i] = dot
	end

	-- Thông báo ngắn ngay trên panel, sống cả khi panel đã đóng
	local toastOffset = Vector2.new(look.Offset.X, look.Offset.Y - look.Size.Y - 8)
	toastHolder = plainFrame("TwistToast", Vector2.new(look.Size.X, 28), Vector2.zero, ctx.gui)
	toastHolder.AnchorPoint = look.AnchorPoint
	local toastScale = Instance.new("UIScale")
	toastScale.Parent = toastHolder
	ctx.addScaled({ frame = toastHolder, scale = toastScale, screenPoint = look.ScreenPoint, offset = toastOffset, minScale = look.MinScale, size = look.Scale })
	toast = label("Toast", toastHolder, 18)
	toast.TextXAlignment = Enum.TextXAlignment.Center
	toast.Size = UDim2.fromScale(1, 1)
	toast.TextTransparency = 1
	toast.TextStrokeTransparency = 1
end

local function render(dt: number, now: number)
	local toastOn = now < toastUntil
	toast.TextTransparency = Util.approach(toast.TextTransparency, if toastOn then 0 else 1, 10, dt)
	toast.TextStrokeTransparency = 0.6 + 0.4 * toast.TextTransparency

	if not open then
		return
	end
	scale.Scale = Util.approach(scale.Scale, fitScale.Scale, 14, dt)

	-- Di chuyển thì thoát (giữ số vòng)
	local h = humanoid
	if h and h.MoveDirection.Magnitude > 0.1 and not finishing then
		quit(now)
		return
	end

	-- Kéo vòng: chỉ cộng chiều kim đồng hồ, giới hạn tốc độ quay
	if dragging and not finishing then
		local a = pointerAngle()
		if a then
			local d = a - lastAngle
			lastAngle = a
			if d > 180 then
				d -= 360
			elseif d < -180 then
				d += 360
			end
			if d > 0 then
				local step = math.min(d, RULES.MaxDegreesPerSecond * dt)
				turned = math.min(RULES.NeedDegrees, turned + step)
				wheelAngle += step
				lastTurnAt = now
				if squeak == nil then
					squeak = Audio.Play2D(SQUEAK_ID)
				end
				renderStats()
				if turned >= RULES.NeedDegrees then
					finish(now)
				end
			elseif d < -RULES.BackwardDegrees then
				shake(now)
			end
		end
	end
	-- Ngừng xoay, thả chuột hoặc đã khoá xong thì tắt tiếng kẽo kẹt
	if squeak and (finishing or not dragging or now - lastTurnAt > SQUEAK_IDLE) then
		stopSqueak()
	end

	-- Giọt nước thưa dần, khoá xong thì ngừng
	local p = turned / RULES.NeedDegrees
	if p < 1 and not finishing then
		dropTimer += dt
		if dropTimer >= RULES.DropEvery.From + p * (RULES.DropEvery.To - RULES.DropEvery.From) then
			dropTimer = 0
			spawnDrop()
		end
	end
end

local function trackHumanoid(character: Model?)
	humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
end

local function isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

-- Vị trí con trỏ trên màn hình, cùng hệ toạ độ với AbsolutePosition (ScreenGui bỏ qua phần topbar)
local function screenPosition(input: InputObject): Vector2
	if input.UserInputType == Enum.UserInputType.Touch then
		local inset = GuiService:GetGuiInset()
		return Vector2.new(input.Position.X, input.Position.Y) + inset
	end
	return UserInputService:GetMouseLocation()
end

-- Server đổi mini game: mở khi là MG1, đóng khi server xoá (xong, huỷ vì quái, đi xa, quá giờ)
local function onMinigameChanged()
	local now = os.clock()
	local kind = player:GetAttribute("InteractMinigame")
	local id = player:GetAttribute("InteractId")
	if kind == KIND and typeof(id) == "string" and id ~= "" then
		if open and currentId == id then
			return
		end
		close(nil, nil, now)
		openGame(id, false)
	elseif open and not demo then
		if finishing then
			close(nil, nil, now)
		else
			kept[currentId] = turned
			close("Interrupted · progress kept", LOOK.AlertColor, now)
		end
	end
end

function Twist.Build(ctx: Util.Context)
	build(ctx)
end

function Twist.Start(ctx: Util.Context)
	controllers = ctx.controllers
	local minigame = controllers.Minigame
	if minigame and minigame.Claim then
		minigame.Claim(KIND) -- khung tạm của K3 thôi tự gửi "Done" cho MG1
	end

	local input = controllers.Input
	if input then
		input.Pressed:Connect(function(action: string)
			if action == "MinigameExit" then
				quit(os.clock())
			end
		end)
	end

	stage.InputBegan:Connect(function(inputObject: InputObject)
		if not open or finishing or not isPointer(inputObject) then
			return
		end
		pointer = screenPosition(inputObject)
		dragging = true
		lastAngle = pointerAngle() or 0
	end)
	UserInputService.InputChanged:Connect(function(inputObject: InputObject)
		local t = inputObject.UserInputType
		if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
			pointer = screenPosition(inputObject)
		end
	end)
	UserInputService.InputEnded:Connect(function(inputObject: InputObject)
		if isPointer(inputObject) then
			endDrag()
		end
	end)

	player:GetAttributeChangedSignal("InteractMinigame"):Connect(onMinigameChanged)
	player:GetAttributeChangedSignal("InteractId"):Connect(onMinigameChanged)

	trackHumanoid(player.Character)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Humanoid", 5)
		trackHumanoid(character)
	end)

	if LOOK.Demo then
		local command = Instance.new("TextChatCommand")
		command.Name = "TwistDemoCommand"
		command.PrimaryAlias = "/van"
		command.Triggered:Connect(function(_source: TextSource, text: string)
			local arg = string.lower(string.match(text, "^%S+%s+(%S+)") or "")
			local now = os.clock()
			if arg == "quai" then
				monsterNear(now)
			elseif open then
				quit(now)
			else
				openGame("demo" .. demoValve, true)
			end
		end)
		command.Parent = TextChatService
	end
end

function Twist.Render(dt: number, now: number)
	render(dt, now)
end

return Twist
