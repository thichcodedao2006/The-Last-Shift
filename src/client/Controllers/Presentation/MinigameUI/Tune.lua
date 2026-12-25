--!strict
-- Controllers/Presentation/MinigameUI/Tune (cụm K7 Trình bày, phía client)
-- Mini game Dò sóng (MG9) · Dò đúng tần số radio trực ban (bước 2 task Dò radio, Đêm 2, nhà ăn 21).
--   Panel giữa màn hình: dải "Doing" + [Q] Exit → mặt radio: thang 87.5–108 MHz, kim đỏ, số tần số, cột tín hiệu,
--   dải sóng (nhiễu khi lệch, sóng đều khi gần đúng) → hàng dưới: "Drag to tune, hold the signal", thanh giữ, số giây.
--   Luật (GDD MG9 "kéo ngang dò, giữ đúng sóng 1 giây"): giữ chuột trái (hoặc chạm) trên mặt radio và kéo ngang để
--   dời kim. Tần số đích ẩn và trôi chậm. Tín hiệu mạnh dần khi kim vào trong Window MHz quanh đích. Kim cách đích
--   không quá Tolerance MHz liền HoldSeconds giây là bắt được sóng; ra khỏi khoảng đó thì đếm lại từ 0.
--   Thoát (Q hoặc di chuyển) gửi "Fail"; vị trí kim và tần số đích giữ ở client cho lần sau.
--   Node có thể ghi đè: MG_DungSai (Tolerance, MHz), MG_GiuGiay (HoldSeconds).
-- Chữ hiện cho người chơi bằng tiếng Anh, cỡ tối thiểu 14 px (kể cả tiêu đề: không lấy Title tiếng Việt của TaskDefs). Chưa có ảnh riêng: mặt radio vẽ bằng Frame, panel dùng chung ảnh mg_panel_lg.
--
-- Nối với server giống Gauge: InteractMinigame = "MG9" thì mở; xong thì chờ tới InteractEnd rồi Minigame.Report "Done".
-- Bản chơi thử không cần server: lệnh chat /tune (mở hoặc đóng), /tune monster (giả lập quái tới gần).
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(script.Parent.Util)
local Audio = require(script.Parent.Parent.Audio)

local corner = Util.corner
local plainFrame = Util.plainFrame
local tween = Util.tween

local player = Players.LocalPlayer

local Tune = {}

local KIND = "MG9"

-- Số luật (MHz, giây). Khi nhóm thống nhất thì chuyển vào Config.Task.Minigame
local RULES = {
	MinFreq = 87.5,
	MaxFreq = 108,
	Tolerance = 0.35, -- kim cách đích không quá bấy nhiêu MHz là "đúng sóng"
	Window = 3, -- bắt đầu nghe thấy tín hiệu khi cách đích bấy nhiêu MHz
	HoldSeconds = 1, -- giữ đúng sóng liền bấy nhiêu giây là xong (GDD)
	StartGap = 5, -- tần số đích cách vị trí kim lúc mở ít nhất bấy nhiêu MHz
	EdgeMargin = 1.5, -- tần số đích không sát hai đầu thang
	DriftSpeed = 0.22, -- tốc độ trôi tối đa của tần số đích (MHz/giây)
	DriftEvery = { 0.8, 1.6 }, -- giây giữa hai lần đổi hướng trôi
	Follow = 16, -- kim bám theo tay nhanh cỡ nào (càng lớn càng sát)
}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg dùng chung với Gauge, co giãn bằng 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	AnchorPoint = Vector2.new(0.5, 0.5),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, 0),
	MinScale = 0.5,
	Scale = 1.66, -- bằng Shelf (MG7): chữ 14 px thiết kế ≈ 17 px trên cửa sổ Play 1600×770
	Size = Vector2.new(470, 330),
	Face = { X = 16, Y = 40, W = 438, H = 236 }, -- mặt radio
	Readout = { X = 14, Y = 12, W = 150, H = 40 }, -- số tần số, tính trong mặt radio
	Signal = { X = 352, Y = 16, BarW = 10, Gap = 4, MaxH = 30, Count = 5 }, -- cột tín hiệu, góc phải trên
	Wave = { X = 14, Y = 64, W = 410, H = 70, Bars = 48 }, -- dải sóng
	Scale_ = { X = 24, Y = 150, W = 390, H = 70 }, -- thang tần số (tên Scale_ vì Scale đã dùng cho cỡ panel)
	FaceColor = Color3.fromRGB(26, 24, 20),
	ScaleColor = Color3.fromRGB(214, 190, 140),
	NeedleColor = Color3.fromRGB(230, 60, 45),
	WaveColor = Color3.fromRGB(120, 200, 140),
	NoiseColor = Color3.fromRGB(150, 150, 140),
	BarOff = Color3.fromRGB(60, 60, 55),
	BarColor = Color3.fromRGB(255, 170, 40),
	DoneColor = Color3.fromRGB(63, 207, 90),
	TextColor = Color3.fromRGB(241, 241, 238),
	OkColor = Color3.fromRGB(157, 255, 180),
	AlertColor = Color3.fromRGB(255, 138, 122),
	Muted = 0.4,
	Font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	KeyFont = Enum.Font.GothamBold,
	TextSize = 14,
	ToastSeconds = 1.8,
	Demo = true,
}

-- Âm (AudioDefs): tiếng rè lặp nhỏ dần khi gần đúng sóng, giọng radio khi bắt được sóng
local STATIC_ID = "Vat_RadioRe"
local VOICE_ID = "Mot_RadioGiong"
local STATIC_MIN = 0.12 -- âm lượng rè còn lại khi đúng sóng (hệ số nhân)

-- Lời radio hiện khi bắt được sóng (manh mối Task A, GDD v0.7)
local MESSAGE = "Duty officer to Platoon 9... gear not returned."

local root: Frame
local scale: UIScale -- scale thật = fitScale × pop (xem Lockpick)
local fitScale: UIScale -- addScaled ghi vào đây; render không được ghi đè
local toast: TextLabel
local cardStroke: UIStroke
local doing: TextLabel
local area: TextButton
local readout: TextLabel
local needle: Frame
local signalBars: { Frame } = {}
local waveBars: { Frame } = {}
local barFill: Frame
local secondsLabel: TextLabel

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local freq = 92 -- vị trí kim (MHz)
local goalFreq = 92 -- vị trí tay đang kéo tới
local target = 100 -- tần số đích (ẩn)
local drift = 0
local driftGoal = 0
local driftAt = 0
local lockTime = 0 -- số giây liền đang đúng sóng
local tolerance = RULES.Tolerance
local holdSeconds = RULES.HoldSeconds
local dragging = false
local pointer: Vector2? = nil
local finishing = false
local toastUntil = 0
local wavePhase = 0
local kept: { [string]: { freq: number, target: number } } = {}
local staticLoop: Audio.Handle? = nil
local humanoid: Humanoid? = nil
local controllers: { [string]: any } = {}
local rng = Random.new()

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
	chip.Size = UDim2.fromOffset(width, 20)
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
	t.TextSize = 14
	t.TextColor3 = LOOK.TextColor
	t.Text = text
	t.Parent = chip
	return chip
end

local function showToast(text: string, color: Color3?, now: number)
	toast.Text = text
	toast.TextColor3 = color or LOOK.TextColor
	toastUntil = now + LOOK.ToastSeconds
end

local function setDoing(title: string, where: string)
	doing.Text = string.format('<b>%s</b><font transparency="%.2f"> · %s</font>', title, LOOK.Muted, where)
end

local function positiveNumber(inst: Instance?, name: string): number?
	local value = if inst then inst:GetAttribute(name) else nil
	return if typeof(value) == "number" and value > 0 then value else nil
end

-- Node đang tương tác (InteractionService ghi InteractId lên node có tag Interactable)
local function nodeOf(id: string): Instance?
	for _, inst in CollectionService:GetTagged("Interactable") do
		if inst:GetAttribute("InteractId") == id then
			return inst
		end
	end
	return nil
end

local function readTask(node: Instance?)
	-- Tiêu đề tiếng Anh ghi ngay ở đây (Title trong TaskDefs còn tiếng Việt); toà chỉ ghi mã
	local where = "tune the duty radio"
	local code = node and node:GetAttribute("Building")
	if typeof(code) == "string" then
		where = "Building " .. code
	end
	setDoing("Radio check", where)
end

local function report(id: string, result: "Done" | "Fail")
	local minigame = controllers.Minigame
	if minigame and minigame.Report then
		minigame.Report(id, result)
	end
end

local function freqToX(f: number): number
	local s = LOOK.Scale_
	return s.X + (f - RULES.MinFreq) / (RULES.MaxFreq - RULES.MinFreq) * s.W
end

-- Toạ độ con trỏ trong khung thiết kế của panel (px), nil nếu chưa có
local function panelPoint(): Vector2?
	local p = pointer
	if p == nil or root.AbsoluteSize.X <= 0 then
		return nil
	end
	return (p - root.AbsolutePosition) / root.AbsoluteSize * LOOK.Size
end

local function freqAtPointer(): number?
	local at = panelPoint()
	if at == nil then
		return nil
	end
	local s = LOOK.Scale_
	local x = at.X - LOOK.Face.X
	local t = math.clamp((x - s.X) / s.W, 0, 1)
	return RULES.MinFreq + t * (RULES.MaxFreq - RULES.MinFreq)
end

local function pickTarget(from: number): number
	local low, high = RULES.MinFreq + RULES.EdgeMargin, RULES.MaxFreq - RULES.EdgeMargin
	for _ = 1, 20 do
		local f = rng:NextNumber(low, high)
		if math.abs(f - from) >= RULES.StartGap then
			return f
		end
	end
	return if from < (low + high) / 2 then high else low
end

local function renderLock()
	local p = math.clamp(lockTime / holdSeconds, 0, 1)
	barFill.Size = UDim2.fromScale(p, 1)
	barFill.BackgroundColor3 = if p >= 1 then LOOK.DoneColor else LOOK.BarColor
	secondsLabel.Text = string.format("%.1fs", math.min(lockTime, holdSeconds))
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	dragging = false
	area.Modal = false
	root.Visible = false
	if staticLoop then
		staticLoop:Stop(0.2)
		staticLoop = nil
	end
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
	lockTime = 0
	drift, driftGoal, driftAt = 0, 0, 0
	local node = if isDemo then nil else nodeOf(id)
	tolerance = positiveNumber(node, "MG_DungSai") or RULES.Tolerance
	holdSeconds = positiveNumber(node, "MG_GiuGiay") or RULES.HoldSeconds
	local saved = kept[id]
	if saved then
		freq, target = saved.freq, saved.target
	else
		freq = rng:NextNumber(RULES.MinFreq + 1, RULES.MaxFreq - 1)
		target = pickTarget(freq)
	end
	goalFreq = freq
	if isDemo then
		setDoing("Radio check", "Building 21")
	else
		readTask(node)
	end
	renderLock()
	if staticLoop == nil then
		staticLoop = Audio.Play2D(STATIC_ID)
	end
	root.Visible = true
	scale.Scale = fitScale.Scale * 0.96
	area.Modal = true -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra để kéo
end

local function quit(now: number)
	if not open or finishing then
		return
	end
	kept[currentId] = { freq = freq, target = target }
	if not demo then
		report(currentId, "Fail")
	end
	close("Exited · dial position kept", nil, now)
end

local function finish(now: number)
	finishing = true
	dragging = false
	kept[currentId] = nil
	renderLock()
	if staticLoop then
		staticLoop:Stop(0.4)
		staticLoop = nil
	end
	Audio.Play2D(VOICE_ID)
	showToast(MESSAGE, LOOK.OkColor, now)
	local id = currentId
	if demo then
		task.delay(1.2, function()
			if open and currentId == id then
				close(nil, nil, os.clock())
			end
		end)
		return
	end
	local finishAt = player:GetAttribute("InteractEnd")
	local wait = if typeof(finishAt) == "number" then finishAt - workspace:GetServerTimeNow() else 0
	task.delay(math.max(wait, 0) + Config.Interaction.MinigameSendDelay, function()
		if player:GetAttribute("InteractId") == id then
			report(id, "Done")
		end
	end)
	task.delay(math.max(wait, 0) + 1.2, function()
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
	showToast("Something is coming...", LOOK.AlertColor, now)
	kept[currentId] = { freq = freq, target = target }
	task.delay(1, function()
		close("Interrupted · dial position kept", LOOK.AlertColor, os.clock())
	end)
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Tune", look.Size, Vector2.zero, ctx.gui)
	root.AnchorPoint = look.AnchorPoint
	root.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	root.Visible = false
	scale = Instance.new("UIScale")
	scale.Parent = root
	fitScale = Instance.new("UIScale")
	ctx.addScaled({ frame = root, scale = fitScale, screenPoint = look.ScreenPoint, offset = look.Offset, minScale = look.MinScale, size = look.Scale })

	local panel = Instance.new("ImageLabel")
	panel.Name = "Panel"
	panel.Image = look.PanelImage
	panel.BackgroundTransparency = 1
	panel.ScaleType = Enum.ScaleType.Slice
	panel.SliceCenter = look.PanelSlice
	panel.SliceScale = 0.5
	panel.Size = UDim2.fromOffset(look.Size.X, look.Size.Y)
	panel.Interactable = false
	panel.Parent = root
	cardStroke = Instance.new("UIStroke")
	cardStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	cardStroke.Thickness = 2
	cardStroke.Transparency = 1
	cardStroke.Parent = panel
	corner(panel, 12)

	doing = label("Doing", root)
	doing.Position = UDim2.fromOffset(16, 8)
	doing.Size = UDim2.fromOffset(look.Size.X - 110, 22)
	doing.TextTruncate = Enum.TextTruncate.AtEnd
	local exitText = label("ExitText", root, 14)
	exitText.Text = "Exit"
	exitText.TextTransparency = look.Muted
	exitText.TextXAlignment = Enum.TextXAlignment.Right
	exitText.AnchorPoint = Vector2.new(1, 0)
	exitText.Position = UDim2.fromOffset(look.Size.X - 16, 10)
	exitText.Size = UDim2.fromOffset(44, 20)
	keyChip("Q", root, UDim2.fromOffset(look.Size.X - 16 - 44 - 28, 9), 22)
	Util.touchExit(ctx, root, look.Size.X)

	-- Mặt radio: cũng là vùng bấm kéo
	local f = look.Face
	area = Instance.new("TextButton")
	area.Name = "Face"
	area.Text = ""
	area.AutoButtonColor = false
	area.BackgroundColor3 = look.FaceColor
	area.BackgroundTransparency = 0.05
	area.Position = UDim2.fromOffset(f.X, f.Y)
	area.Size = UDim2.fromOffset(f.W, f.H)
	area.ClipsDescendants = true
	area.Parent = root
	corner(area, 8)
	local faceStroke = Instance.new("UIStroke")
	faceStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	faceStroke.Color = look.ScaleColor
	faceStroke.Transparency = 0.6
	faceStroke.Parent = area

	-- Số tần số
	local r = look.Readout
	readout = label("Readout", area, 26)
	readout.Position = UDim2.fromOffset(r.X, r.Y)
	readout.Size = UDim2.fromOffset(r.W, r.H)
	readout.TextColor3 = look.ScaleColor
	local unit = label("Unit", area, 14)
	unit.Text = "MHz"
	unit.TextTransparency = look.Muted
	unit.Position = UDim2.fromOffset(r.X + 92, r.Y + 13)
	unit.Size = UDim2.fromOffset(40, 20)

	-- Cột tín hiệu
	local sg = look.Signal
	local sigText = label("SignalText", area, 14)
	sigText.Text = "SIGNAL"
	sigText.TextTransparency = look.Muted
	sigText.Position = UDim2.fromOffset(sg.X - 66, sg.Y + sg.MaxH - 17)
	sigText.Size = UDim2.fromOffset(62, 18)
	for i = 1, sg.Count do
		local h = sg.MaxH * i / sg.Count
		local bar = plainFrame("Signal" .. i, Vector2.new(sg.BarW, h), Vector2.new(sg.X + (i - 1) * (sg.BarW + sg.Gap), sg.Y + sg.MaxH - h), area)
		bar.BackgroundTransparency = 0
		bar.BackgroundColor3 = look.BarOff
		corner(bar, 2)
		signalBars[i] = bar
	end

	-- Dải sóng: các cột mảnh, cao thấp theo nhiễu hoặc theo sóng
	local w = look.Wave
	local step = w.W / w.Bars
	for i = 1, w.Bars do
		local bar = plainFrame("Wave" .. i, Vector2.new(math.max(step - 3, 2), 4), Vector2.new(w.X + (i - 1) * step, w.Y + w.H / 2 - 2), area)
		bar.BackgroundTransparency = 0.1
		bar.BackgroundColor3 = look.NoiseColor
		corner(bar, 1)
		waveBars[i] = bar
	end

	-- Thang tần số: vạch mỗi 0.5 MHz, vạch dài và số mỗi 2 MHz
	local s = look.Scale_
	local baseLine = plainFrame("ScaleLine", Vector2.new(s.W, 2), Vector2.new(s.X, s.Y + 30), area)
	baseLine.BackgroundTransparency = 0.2
	baseLine.BackgroundColor3 = look.ScaleColor
	local mhz = 88
	while mhz <= RULES.MaxFreq do
		local x = freqToX(mhz)
		local long = mhz % 2 == 0
		local tickH = if long then 14 else 7
		local tick = plainFrame("Tick", Vector2.new(if long then 2 else 1, tickH), Vector2.new(x - 0.5, s.Y + 30 - tickH), area)
		tick.BackgroundTransparency = if long then 0.1 else 0.45
		tick.BackgroundColor3 = look.ScaleColor
		if long then
			local num = label("Num", area, 14)
			num.Text = tostring(mhz)
			num.TextColor3 = look.ScaleColor
			num.TextXAlignment = Enum.TextXAlignment.Center
			num.Position = UDim2.fromOffset(x - 18, s.Y + 35)
			num.Size = UDim2.fromOffset(36, 18)
			num.ZIndex = 4 -- số nằm trên kim đỏ (kim ZIndex 3)
		end
		mhz += 0.5
	end

	-- Kim đỏ
	needle = plainFrame("Needle", Vector2.new(3, s.H), Vector2.new(freqToX(freq) - 1.5, s.Y - 4), area)
	needle.BackgroundTransparency = 0
	needle.BackgroundColor3 = look.NeedleColor
	needle.ZIndex = 3
	corner(needle, 1)

	-- Hàng dưới: chữ hướng dẫn, thanh giữ, số giây
	local fy = f.Y + f.H + 12
	local hintText = label("HintText", root)
	hintText.Text = "Drag to tune · hold the signal"
	hintText.Position = UDim2.fromOffset(f.X + 4, fy)
	hintText.Size = UDim2.fromOffset(270, 26)
	local track = plainFrame("Bar", Vector2.new(130, 8), Vector2.new(look.Size.X - 24 - 50 - 130, fy + 9), root)
	track.BackgroundTransparency = 0.88
	track.BackgroundColor3 = Color3.new(1, 1, 1)
	corner(track, 4)
	barFill = plainFrame("Fill", Vector2.new(0, 8), Vector2.zero, track)
	barFill.BackgroundTransparency = 0
	barFill.BackgroundColor3 = look.BarColor
	corner(barFill, 4)
	secondsLabel = label("Seconds", root)
	secondsLabel.TextXAlignment = Enum.TextXAlignment.Right
	secondsLabel.Position = UDim2.fromOffset(look.Size.X - 24 - 46, fy)
	secondsLabel.Size = UDim2.fromOffset(46, 26)

	-- Thông báo ngắn ngay trên mép trên panel, sống cả khi panel đã đóng
	local toastOffset = Vector2.new(look.Offset.X, look.Offset.Y - look.Size.Y * look.AnchorPoint.Y - 8)
	local toastHolder = plainFrame("TuneToast", Vector2.new(look.Size.X + 120, 28), Vector2.zero, ctx.gui)
	toastHolder.AnchorPoint = Vector2.new(0.5, 1)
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

	local h = humanoid
	if h and h.MoveDirection.Magnitude > 0.1 and not finishing then
		quit(now)
		return
	end

	if not finishing then
		if dragging then
			goalFreq = freqAtPointer() or goalFreq
		end
		freq = Util.approach(freq, goalFreq, RULES.Follow, dt)

		-- tần số đích trôi chậm, đổi hướng ngẫu nhiên
		if now >= driftAt then
			driftGoal = rng:NextNumber(-RULES.DriftSpeed, RULES.DriftSpeed)
			driftAt = now + rng:NextNumber(RULES.DriftEvery[1], RULES.DriftEvery[2])
		end
		drift = Util.approach(drift, driftGoal, 2, dt)
		target = math.clamp(target + drift * dt, RULES.MinFreq + RULES.EdgeMargin, RULES.MaxFreq - RULES.EdgeMargin)

		local off = math.abs(freq - target)
		if off <= tolerance then
			lockTime += dt
		else
			lockTime = 0
		end
		renderLock()
		if lockTime >= holdSeconds then
			finish(now)
		end
	end

	-- Hình: kim, số, cột tín hiệu, dải sóng
	local s = LOOK.Scale_
	needle.Position = UDim2.fromOffset(freqToX(freq) - 1.5, s.Y - 4)
	readout.Text = string.format("%.1f", freq)
	local strength = if finishing then 1 else math.clamp(1 - math.abs(freq - target) / RULES.Window, 0, 1)
	local locked = finishing or math.abs(freq - target) <= tolerance
	if staticLoop then
		staticLoop:SetVolume(STATIC_MIN + (1 - STATIC_MIN) * (1 - strength))
	end
	local lit = math.floor(strength * #signalBars + 0.5)
	for i, bar in signalBars do
		bar.BackgroundColor3 = if i <= lit then (if locked then LOOK.DoneColor else LOOK.BarColor) else LOOK.BarOff
	end
	wavePhase += dt * (4 + 6 * strength)
	local w = LOOK.Wave
	local count = #waveBars
	for i, bar in waveBars do
		local clean = math.abs(math.sin(wavePhase + i / count * math.pi * 4)) * 0.9 + 0.1
		local noise = rng:NextNumber(0.05, 1)
		local k = strength * strength
		local hgt = math.max(3, w.H * (clean * k + noise * (1 - k) * 0.7))
		bar.Size = UDim2.fromOffset(bar.Size.X.Offset, hgt)
		bar.Position = UDim2.fromOffset(bar.Position.X.Offset, w.Y + (w.H - hgt) / 2)
		bar.BackgroundColor3 = LOOK.NoiseColor:Lerp(if locked then LOOK.DoneColor else LOOK.WaveColor, k)
	end
end

local function trackHumanoid(character: Model?)
	humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
end

-- Toạ độ con trỏ cùng hệ với AbsolutePosition (trừ GuiInset như Find)
local function screenPosition(input: InputObject): Vector2
	if input.UserInputType == Enum.UserInputType.Touch then
		return Vector2.new(input.Position.X, input.Position.Y)
	end
	return UserInputService:GetMouseLocation() - GuiService:GetGuiInset()
end

local function isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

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
			kept[currentId] = { freq = freq, target = target }
			close("Interrupted · dial position kept", LOOK.AlertColor, now)
		end
	end
end

function Tune.Build(ctx: Util.Context)
	build(ctx)
end

function Tune.Start(ctx: Util.Context)
	controllers = ctx.controllers
	local minigame = controllers.Minigame
	if minigame and minigame.Claim then
		minigame.Claim(KIND)
	end

	local input = controllers.Input
	if input then
		input.Pressed:Connect(function(action: string)
			if action == "MinigameExit" then
				quit(os.clock())
			end
		end)
	end

	area.InputBegan:Connect(function(inputObject: InputObject)
		if open and not finishing and isPointer(inputObject) then
			dragging = true
			pointer = screenPosition(inputObject)
		end
	end)
	UserInputService.InputChanged:Connect(function(inputObject: InputObject)
		local t = inputObject.UserInputType
		if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
			pointer = screenPosition(inputObject)
		end
	end)
	UserInputService.InputEnded:Connect(function(inputObject: InputObject)
		if isPointer(inputObject) then
			dragging = false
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
		command.Name = "TuneDemoCommand"
		command.PrimaryAlias = "/tune"
		command.Triggered:Connect(function(_source: TextSource, text: string)
			local arg = string.lower(string.match(text, "^%S+%s+(%S+)") or "")
			local now = os.clock()
			if arg == "monster" then
				monsterNear(now)
			elseif open then
				quit(now)
			else
				openGame("demo", true)
			end
		end)
		command.Parent = TextChatService
	end
end

function Tune.Render(dt: number, now: number)
	render(dt, now)
end

return Tune
