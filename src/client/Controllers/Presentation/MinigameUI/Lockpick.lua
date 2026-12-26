--!strict
-- Controllers/Presentation/MinigameUI/Lockpick (cụm K7 Trình bày, phía client)
-- Mini game Bẻ khoá (MG8) · mở khoá cửa bị khoá sẵn (Thành 02/12, kiểu Outlast Trials).
--   Panel giữa màn hình: dải "Đang làm" + đồng hồ đếm ngược + [Q] Thoát → mặt khoá tròn có kim quay
--   → hàng dưới: gợi ý, 3 dấu hỏng, 3 chấm thành công.
--   Mặt khoá: xám luôn 50%, nửa còn lại là một khối đỏ + xanh liền nhau (xanh bên trái hoặc phải đỏ), đặt ngẫu nhiên.
--   Xanh 15% → 10% → 5% theo số lần thành công, đỏ là phần còn lại của khối (35% → 40% → 45%).
--   Bấm chuột / chạm ở bất kỳ đâu: kim dừng một nhịp ở chỗ vừa bấm, chấm màu đánh dấu trên mép.
--     Xám: không tính gì. Đỏ: panel rung, 1 lần hỏng. Xanh: 1 lần thành công, kim quay nhanh thêm.
--     Sau mỗi lần thành công hoặc hỏng: xếp lại vị trí đỏ – xanh.
--   3 lần thành công: mở khoá. 3 lần hỏng hoặc hết giờ: văng ra, vào lại làm từ đầu.
--   Thoát (Q hoặc di chuyển) cũng huỷ lượt, không giữ tiến độ.
-- Nối với server giống Find: InteractMinigame = "MG8" thì mở; thắng thì chờ tới InteractEnd rồi Minigame.Report
-- "Done" (server mở khoá cửa, DoorService); thua, hết giờ hoặc thoát thì Report "Fail".
-- Bản chơi thử không cần server: lệnh chat /bekhoa (mở hoặc đóng).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(script.Parent.Util)
local BuildingNames = require(script.Parent.Parent.HUD.BuildingNames) -- tên toà hiển thị (tiếng Anh)

local corner = Util.corner
local plainFrame = Util.plainFrame

local player = Players.LocalPlayer

local Lockpick = {}

local KIND = "MG8"

-- Số luật. Khi nhóm thống nhất thì chuyển vào Config.Task.Minigame
local RULES = {
	Seconds = 15, -- đếm ngược; hết giờ là thua
	NeedOk = 3,
	MaxFail = 3,
	GreenPct = { 15, 10, 5 }, -- % vòng của vùng xanh theo số lần đã thành công (0, 1, 2); 15/12/8 → 15/10/5 (Thành 02/12)
	BlockPct = 50, -- đỏ + xanh luôn chiếm 50%, xám 50%
	Speed = 260, -- độ/giây lúc đầu
	SpeedStep = 40, -- nhanh thêm bấy nhiêu độ/giây sau mỗi lần thành công
	PauseSeconds = 0.45, -- kim dừng sau mỗi lần bấm
	ShakeSeconds = 0.32,
}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg 1120×600 dùng chung với các mini game khác, 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	AnchorPoint = Vector2.new(0.5, 0.5),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, -30),
	MinScale = 0.5,
	Scale = 1.5,
	Size = Vector2.new(520, 470),
	Dial = { X = 260, Y = 232, Ring = 176, Disc = 150, Hub = 36, Spokes = 180, Lines = 60 },
	GreyColor = Color3.fromRGB(62, 70, 82),
	RedColor = Color3.fromRGB(196, 71, 60),
	GreenColor = Color3.fromRGB(169, 217, 107),
	FaceColor = Color3.fromRGB(15, 14, 13),
	RimColor = Color3.fromRGB(74, 69, 65),
	NeedleColor = Color3.fromRGB(235, 231, 223),
	HubColor = Color3.fromRGB(215, 211, 203),
	DoneColor = Color3.fromRGB(63, 207, 90),
	WrongColor = Color3.fromRGB(255, 74, 58),
	TextColor = Color3.fromRGB(241, 241, 238),
	OkColor = Color3.fromRGB(157, 255, 180),
	AlertColor = Color3.fromRGB(255, 138, 122),
	DimColor = Color3.fromRGB(79, 74, 69),
	Muted = 0.4,
	Font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	TextSize = 14,
	ToastSeconds = 1.8,
	Demo = true,
}

type Mark = { angle: number, kind: string }

local root: Frame
local body: Frame -- nội dung panel, rung khi trúng đỏ
local scale: UIScale -- scale thật = fitScale × pop
local fitScale: UIScale
local pop = 1
local catcher: TextButton -- nút trong suốt phủ màn hình: bấm / chạm ở đâu cũng tính, và thả chuột khỏi góc nhìn thứ nhất
local doing: TextLabel
local timer: TextLabel
local hint: TextLabel
local spokes: { Frame } = {} -- mỗi nan một góc 360 / Spokes độ, tô theo vùng
local needle: Frame
local markDot: Frame
local okDots: { Frame } = {}
local failMarks: { { Frame } } = {}
local toast: TextLabel

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local finishing = false
local controllers: { [string]: any } = {}
local angle = 0
local start = 0 -- góc bắt đầu của khối đỏ + xanh (0 = đỉnh, theo chiều kim đồng hồ)
local greenFirst = true
local greenDeg = 54
local ok = 0
local fails = 0
local deadline = 0
local pausedUntil = 0
local reshuffle = false
local mark: Mark? = nil
local shakeUntil = 0
local ending: string? = nil -- "won" | "kicked" | "timeout": chờ hết nhịp dừng kim rồi đóng
local toastUntil = 0
local humanoid: Humanoid? = nil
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

local function circle(name: string, parent: Instance, center: Vector2, radius: number, color: Color3): Frame
	local f = plainFrame(name, Vector2.new(radius * 2, radius * 2), center, parent)
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.BackgroundTransparency = 0
	f.BackgroundColor3 = color
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = f
	return f
end

-- Thanh xoay quanh tâm mặt khoá: khung dài 2 × length đặt giữa tâm, chỉ nửa trên có màu, nên Rotation (xoay
-- quanh tâm khung) chính là xoay quanh tâm mặt khoá
local function radial(name: string, parent: Instance, width: number, from: number, to: number, color: Color3): (Frame, Frame)
	local d = LOOK.Dial
	local holder = plainFrame(name, Vector2.new(width, to * 2), Vector2.new(d.X, d.Y), parent)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	local bar = plainFrame("Bar", Vector2.new(width, to - from), Vector2.zero, holder)
	bar.BackgroundTransparency = 0
	bar.BackgroundColor3 = color
	return holder, bar
end

local function pointOn(a: number, r: number): Vector2
	local rad = math.rad(a)
	return Vector2.new(LOOK.Dial.X + r * math.sin(rad), LOOK.Dial.Y - r * math.cos(rad))
end

local function blockDeg(): number
	return RULES.BlockPct * 3.6
end

-- Vùng của góc a: "green" | "red" | "grey"
local function zoneAt(a: number): string
	local rel = (a - start) % 360
	if rel >= blockDeg() then
		return "grey"
	end
	local redDeg = blockDeg() - greenDeg
	if greenFirst then
		return if rel < greenDeg then "green" else "red"
	end
	return if rel < redDeg then "red" else "green"
end

local function paintDial()
	local n = #spokes
	for i, spoke in spokes do
		local a = (i - 0.5) * 360 / n
		local kind = zoneAt(a)
		local bar = spoke:FindFirstChild("Bar") :: Frame
		bar.BackgroundColor3 = if kind == "green" then LOOK.GreenColor elseif kind == "red" then LOOK.RedColor else LOOK.GreyColor
	end
end

local function newLayout()
	start = rng:NextNumber(0, 360)
	greenFirst = rng:NextNumber() < 0.5
	greenDeg = RULES.GreenPct[math.min(ok, #RULES.GreenPct - 1) + 1] * 3.6
	paintDial()
end

local function showToast(text: string, color: Color3?, now: number)
	toast.Text = text
	toast.TextColor3 = color or LOOK.TextColor
	toastUntil = now + LOOK.ToastSeconds
end

local function renderCounts()
	for i, dot in okDots do
		local done = i <= ok
		dot.BackgroundTransparency = if done then 0 else 1
		local stroke = dot:FindFirstChildOfClass("UIStroke") :: UIStroke
		stroke.Color = if done then LOOK.DoneColor else LOOK.TextColor
		stroke.Transparency = if done then 0 else 0.5
	end
	for i, bars in failMarks do
		for _, bar in bars do
			bar.BackgroundColor3 = if i <= fails then LOOK.WrongColor else LOOK.DimColor
		end
	end
end

local function report(id: string, result: string)
	local minigame = controllers.Minigame
	if minigame and minigame.Report then
		minigame.Report(id, result)
	end
end

local function nodeOf(id: string): Instance?
	for _, inst in CollectionService:GetTagged("Interactable") do
		if inst:GetAttribute("InteractId") == id then
			return inst
		end
	end
	return nil
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	finishing = false
	root.Visible = false
	catcher.Visible = false
	catcher.Modal = false
	if message then
		showToast(message, color, now)
	end
end

local function openGame(isDemo: boolean, id: string, title: string?)
	open = true
	demo = isDemo
	currentId = id
	finishing = false
	ok = 0
	fails = 0
	player:SetAttribute("LockPins", 0) -- số chốt đã ăn, chỉ trên máy này (TaskScareFx đọc)
	angle = rng:NextNumber(0, 360)
	pausedUntil = 0
	reshuffle = false
	mark = nil
	ending = nil
	shakeUntil = 0
	deadline = os.clock() + RULES.Seconds
	newLayout()
	renderCounts()
	markDot.Visible = false
	hint.Text = "Click / tap when the needle is in the green zone"
	doing.Text = string.format('<b>Pick the lock</b><font transparency="%.2f"> · %s</font>', LOOK.Muted, title or "")
	root.Visible = true
	catcher.Visible = true
	catcher.Modal = true -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra
	pop = 0.96
	scale.Scale = fitScale.Scale * pop
end

-- Thua (hỏng 3 lần, hết giờ) hoặc thoát: báo server huỷ lượt, lần sau vào lại làm từ đầu
local function fail(message: string, color: Color3?, now: number)
	if not open or finishing then
		return
	end
	if not demo then
		report(currentId, "Fail")
	end
	close(message, color, now)
end

local function quit(now: number)
	fail("Left · still locked", nil, now)
end

-- Thắng: chờ tới InteractEnd (server không nhận kết quả sớm hơn MinSeconds) rồi báo "Done"
local function win(now: number)
	finishing = true
	showToast("Door unlocked", LOOK.OkColor, now)
	if demo then
		task.delay(0.6, function()
			close(nil, nil, os.clock())
		end)
		return
	end
	local id = currentId
	local finishAt = player:GetAttribute("InteractEnd")
	local wait = if typeof(finishAt) == "number" then finishAt - workspace:GetServerTimeNow() else 0
	task.delay(math.max(wait, 0) + Config.Interaction.MinigameSendDelay, function()
		if player:GetAttribute("InteractId") == id then
			report(id, "Done")
		end
	end)
	task.delay(math.max(wait, 0) + 0.6, function()
		if open and currentId == id and finishing then
			close(nil, nil, os.clock())
		end
	end)
end

local function pick(now: number)
	if not open or finishing or ending or now < pausedUntil then
		return
	end
	local kind = zoneAt(angle)
	pausedUntil = now + RULES.PauseSeconds
	mark = { angle = angle, kind = kind }
	local p = pointOn(angle, LOOK.Dial.Disc + 12)
	markDot.Position = UDim2.fromOffset(p.X, p.Y)
	markDot.BackgroundColor3 = if kind == "green" then LOOK.DoneColor elseif kind == "red" then LOOK.WrongColor else LOOK.TextColor
	markDot.Visible = true
	if kind == "green" then
		ok += 1
		player:SetAttribute("LockPins", ok)
		reshuffle = true
		hint.Text = '<font color="#9DFFB4">Hit! One pin set</font>'
		if ok >= RULES.NeedOk then
			ending = "won"
		end
	elseif kind == "red" then
		fails += 1
		reshuffle = true
		shakeUntil = now + RULES.ShakeSeconds
		hint.Text = '<font color="#FF8A7A">Miss · the lock rattles</font>'
		if fails >= RULES.MaxFail then
			ending = "kicked"
		end
	end
	renderCounts()
end

local function render(dt: number, now: number)
	toast.TextTransparency = Util.approach(toast.TextTransparency, if now < toastUntil then 0 else 1, 10, dt)
	toast.TextStrokeTransparency = 0.6 + 0.4 * toast.TextTransparency
	if not open then
		return
	end
	pop = Util.approach(pop, 1, 14, dt)
	scale.Scale = fitScale.Scale * pop
	if finishing then
		return -- đã thắng, chờ báo server rồi đóng
	end

	local h = humanoid
	if h and h.MoveDirection.Magnitude > 0.1 then
		quit(now)
		return
	end

	-- đồng hồ
	local left = math.max(0, deadline - now)
	local secs = math.ceil(left)
	timer.Text = string.format("0:%02d", secs)
	timer.TextColor3 = if secs <= 5 then LOOK.AlertColor else LOOK.TextColor
	if left <= 0 and not ending then
		ending = "timeout"
		pausedUntil = now
	end

	-- rung khi trúng đỏ
	if now < shakeUntil then
		local t = 1 - (shakeUntil - now) / RULES.ShakeSeconds
		body.Position = UDim2.fromOffset(math.sin(t * math.pi * 7) * 7 * (1 - t), 0)
	else
		body.Position = UDim2.fromOffset(0, 0)
	end

	if now < pausedUntil then
		return -- kim dừng đúng chỗ vừa bấm
	end
	if mark then
		mark = nil
		markDot.Visible = false
		if reshuffle then
			reshuffle = false
			newLayout()
		end
		if not ending then
			hint.Text = "Click / tap when the needle is in the green zone"
		end
	end
	if ending == "won" then
		ending = nil
		win(now)
		return
	elseif ending == "kicked" then
		fail("Lock jammed", LOOK.AlertColor, now)
		return
	elseif ending == "timeout" then
		fail("Time's up", LOOK.AlertColor, now)
		return
	end
	angle = (angle + (RULES.Speed + RULES.SpeedStep * ok) * dt) % 360
	needle.Rotation = angle
end

local function build(ctx: Util.Context)
	local look = LOOK
	local d = look.Dial
	root = plainFrame("Lockpick", look.Size, Vector2.zero, ctx.gui)
	root.AnchorPoint = look.AnchorPoint
	root.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	root.Visible = false
	root.ZIndex = 2
	scale = Instance.new("UIScale")
	scale.Parent = root
	fitScale = Instance.new("UIScale") -- addScaled ghi vào đây, scale = fitScale × pop (xem Find)
	ctx.addScaled({ frame = root, scale = fitScale, screenPoint = look.ScreenPoint, offset = look.Offset, minScale = look.MinScale, size = look.Scale })

	catcher = Instance.new("TextButton")
	catcher.Name = "LockpickTap"
	catcher.Text = ""
	catcher.AutoButtonColor = false
	catcher.BackgroundTransparency = 1
	catcher.Size = UDim2.fromScale(1, 1)
	catcher.Visible = false
	catcher.ZIndex = 1
	catcher.Parent = ctx.gui
	catcher.InputBegan:Connect(function(input: InputObject)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			pick(os.clock())
		end
	end)

	body = plainFrame("Body", look.Size, Vector2.zero, root)
	local panel = Instance.new("ImageLabel")
	panel.Name = "Panel"
	panel.Image = look.PanelImage
	panel.BackgroundTransparency = 1
	panel.ScaleType = Enum.ScaleType.Slice
	panel.SliceCenter = look.PanelSlice
	panel.SliceScale = 0.5
	panel.Size = UDim2.fromScale(1, 1)
	panel.Parent = body
	corner(panel, 12)

	doing = label("Doing", body)
	doing.Position = UDim2.fromOffset(16, 8)
	doing.Size = UDim2.fromOffset(look.Size.X - 200, 22)
	doing.TextTruncate = Enum.TextTruncate.AtEnd
	timer = label("Timer", body, 18)
	timer.TextXAlignment = Enum.TextXAlignment.Right
	timer.AnchorPoint = Vector2.new(1, 0)
	timer.Position = UDim2.fromOffset(look.Size.X - 100, 7)
	timer.Size = UDim2.fromOffset(60, 22)
	local exitText = label("ExitText", body, 12)
	exitText.Text = "Exit"
	exitText.TextTransparency = look.Muted
	exitText.TextXAlignment = Enum.TextXAlignment.Right
	exitText.AnchorPoint = Vector2.new(1, 0)
	exitText.Position = UDim2.fromOffset(look.Size.X - 16, 10)
	exitText.Size = UDim2.fromOffset(40, 18)
	local chip = plainFrame("Key", Vector2.new(20, 18), Vector2.new(look.Size.X - 16 - 40 - 24, 10), body)
	chip.BackgroundColor3 = Color3.new(0, 0, 0)
	chip.BackgroundTransparency = 0.4
	corner(chip, 4)
	local chipStroke = Instance.new("UIStroke")
	chipStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	chipStroke.Color = look.TextColor
	chipStroke.Parent = chip
	local chipText = label("Text", chip, 11)
	chipText.Text = "Q"
	chipText.Size = UDim2.fromScale(1, 1)
	chipText.TextXAlignment = Enum.TextXAlignment.Center
	Util.touchExit(ctx, body, look.Size.X)

	-- Mặt khoá
	local center = Vector2.new(d.X, d.Y)
	local ring = circle("Ring", body, center, d.Ring, look.FaceColor)
	local ringStroke = Instance.new("UIStroke")
	ringStroke.Color = look.RimColor
	ringStroke.Thickness = 3
	ringStroke.Parent = ring
	local face = plainFrame("Face", look.Size, Vector2.zero, body)
	for i = 1, d.Spokes do
		local holder = radial("Spoke" .. i, face, math.ceil(2 * math.pi * d.Disc / d.Spokes) + 1, d.Hub, d.Disc, look.GreyColor)
		holder.Rotation = (i - 0.5) * 360 / d.Spokes
		spokes[i] = holder
	end
	for i = 1, d.Lines do
		local holder, bar = radial("Line" .. i, face, 2, d.Hub, d.Disc, look.FaceColor)
		holder.Rotation = (i - 1) * 360 / d.Lines
		bar.BackgroundTransparency = 0.45
	end
	-- viền tối che mép răng cưa của các nan
	local rim = circle("Rim", body, center, d.Disc + 3, look.FaceColor)
	rim.BackgroundTransparency = 1
	local rimStroke = Instance.new("UIStroke")
	rimStroke.Color = look.FaceColor
	rimStroke.Thickness = 8
	rimStroke.Parent = rim
	-- tam giác chỉ ở đỉnh
	local tip = plainFrame("Tip", Vector2.new(12, 12), Vector2.new(d.X, d.Y - d.Ring + 10), body)
	tip.AnchorPoint = Vector2.new(0.5, 0.5)
	tip.Rotation = 45
	tip.BackgroundTransparency = 0
	tip.BackgroundColor3 = look.NeedleColor
	markDot = circle("Mark", body, center, 9, look.TextColor)
	markDot.Visible = false
	local markStroke = Instance.new("UIStroke")
	markStroke.Color = look.FaceColor
	markStroke.Thickness = 3
	markStroke.Parent = markDot
	local needleHolder, needleBar = radial("Needle", body, 6, 0, d.Disc - 22, look.NeedleColor)
	needle = needleHolder
	corner(needleBar, 3)
	local needleStroke = Instance.new("UIStroke")
	needleStroke.Color = look.FaceColor
	needleStroke.Thickness = 2
	needleStroke.Parent = needleBar
	local hub = circle("Hub", body, center, d.Hub, look.HubColor)
	local hubStroke = Instance.new("UIStroke")
	hubStroke.Color = look.FaceColor
	hubStroke.Thickness = 4
	hubStroke.Parent = hub
	local hole = circle("Keyhole", hub, Vector2.new(d.Hub, d.Hub), 13, look.HubColor)
	local holeStroke = Instance.new("UIStroke")
	holeStroke.Color = Color3.fromRGB(107, 102, 96)
	holeStroke.Thickness = 3
	holeStroke.Parent = hole

	-- Hàng dưới: gợi ý, dấu hỏng, chấm thành công
	local fy = d.Y + d.Ring + 16
	hint = label("Hint", body)
	hint.Position = UDim2.fromOffset(18, fy)
	hint.Size = UDim2.fromOffset(300, 22)
	for i = 1, RULES.MaxFail do
		local x = look.Size.X - 16 - 12 * 2 - 18 * 3 - 14 - (RULES.MaxFail - i) * 22
		local holder = plainFrame("Fail" .. i, Vector2.new(16, 16), Vector2.new(x, fy + 3), body)
		local bars = {}
		for k, rot in { 45, -45 } do
			local bar = plainFrame("Bar" .. k, Vector2.new(18, 3), Vector2.new(8, 8), holder)
			bar.AnchorPoint = Vector2.new(0.5, 0.5)
			bar.Rotation = rot
			bar.BackgroundTransparency = 0
			bar.BackgroundColor3 = look.DimColor
			corner(bar, 2)
			table.insert(bars, bar)
		end
		failMarks[i] = bars
	end
	for i = 1, RULES.NeedOk do
		local dot = plainFrame("Ok" .. i, Vector2.new(12, 12), Vector2.new(look.Size.X - 16 - (RULES.NeedOk - i) * 20 - 12, fy + 5), body)
		dot.BackgroundColor3 = look.DoneColor
		corner(dot, 6)
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = 1.5
		stroke.Parent = dot
		okDots[i] = dot
	end

	-- Thông báo ngắn ngay trên mép trên panel, sống cả khi panel đã đóng
	local toastOffset = Vector2.new(look.Offset.X, look.Offset.Y - look.Size.Y * look.AnchorPoint.Y - 8)
	local toastHolder = plainFrame("LockpickToast", Vector2.new(look.Size.X, 28), Vector2.zero, ctx.gui)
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

local function trackHumanoid(character: Model?)
	humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
end

-- Server giao / thu mini game qua Attribute của người chơi (InteractionService)
local function onMinigameChanged()
	local now = os.clock()
	local kind = player:GetAttribute("InteractMinigame")
	local id = player:GetAttribute("InteractId")
	if kind == KIND and typeof(id) == "string" and id ~= "" then
		if open and currentId == id then
			return
		end
		close(nil, nil, now)
		local node = nodeOf(id)
		local building = node and node:GetAttribute("Building")
		openGame(false, id, if typeof(building) == "string" then BuildingNames.Get(building) else nil)
	elseif open and not demo then
		if finishing then
			close(nil, nil, now)
		else
			close("Interrupted · still locked", LOOK.AlertColor, now)
		end
	end
end

function Lockpick.Build(ctx: Util.Context)
	build(ctx)
end

function Lockpick.Start(ctx: Util.Context)
	controllers = ctx.controllers
	local minigame = controllers.Minigame
	if minigame and minigame.Claim then
		minigame.Claim(KIND)
	end
	player:GetAttributeChangedSignal("InteractMinigame"):Connect(onMinigameChanged)
	player:GetAttributeChangedSignal("InteractId"):Connect(onMinigameChanged)
	local input = controllers.Input
	if input then
		input.Pressed:Connect(function(action: string)
			if action == "MinigameExit" then
				quit(os.clock())
			end
		end)
	end
	UserInputService.InputBegan:Connect(function(inputObject: InputObject, processed: boolean)
		-- dự phòng khi Input chưa có hành động MinigameExit
		if not processed and inputObject.KeyCode == Enum.KeyCode.Q and open then
			quit(os.clock())
		end
	end)

	trackHumanoid(player.Character)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Humanoid", 5)
		trackHumanoid(character)
	end)

	if LOOK.Demo then
		local command = Instance.new("TextChatCommand")
		command.Name = "LockpickDemoCommand"
		command.PrimaryAlias = "/bekhoa"
		command.Triggered:Connect(function()
			if open then
				quit(os.clock())
			else
				openGame(true, "demo", "demo")
			end
		end)
		command.Parent = TextChatService
	end
end

function Lockpick.Render(dt: number, now: number)
	render(dt, now)
end

Lockpick.Kind = KIND
return Lockpick
