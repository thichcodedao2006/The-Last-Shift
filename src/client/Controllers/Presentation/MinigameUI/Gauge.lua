--!strict
-- Controllers/Presentation/MinigameUI/Gauge (cụm K7 Trình bày, phía client)
-- Mini game Giữ kim (MG6) · Nạp áp bình chữa cháy mới (bước "Thay bình chữa cháy" của task Dọn dẹp dãy nhà).
--   Panel căng giữa màn hình: dải "Đang làm" + [Q] Thoát → bình chữa cháy có cò bóp (trái) và đồng hồ áp suất
--   lớn (phải) → hàng dưới: biểu tượng giữ + "Keep the needle in the green zone", thanh tiến độ, số giây.
--   Luật: giữ chuột trái (hoặc Space) thì van mở, áp tăng, cò bị ấn xuống; thả ra thì áp tụt. Kim còn bị khí giật
--   ngẫu nhiên nên phải nhấp nhả để giữ trong vùng xanh. Kim trong vùng xanh thì tiến độ chạy; cộng dồn đủ
--   NeedSeconds giây là xong. Quá áp (đỏ bên phải) thì khí xì ở van và tiến độ lùi nhẹ; thiếu áp thì đứng yên.
--   Thoát (Q hoặc di chuyển) gửi "Fail" và giữ số giây đã nạp của bình đó ở client cho lần sau.
--   Thang đồng hồ 0–15 bar trên 270°: góc = −135° + 18° × bar (khớp ảnh giukim_gauge dựng từ mg6_gauge_zones.svg).
--
-- Nối với server giống Twist: InteractMinigame = "MG6" thì mở; xong thì chờ tới InteractEnd rồi Minigame.Report "Done".
-- Bản chơi thử không cần server: lệnh chat /kim (mở hoặc đóng), /kim quai (giả lập quái tới gần).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Defs = require(ReplicatedStorage.Shared.Defs)
local BuildingNames = require(script.Parent.Parent.HUD.BuildingNames) -- tên toà hiển thị (tiếng Anh)
local Util = require(script.Parent.Util)

local corner = Util.corner
local plainFrame = Util.plainFrame
local tween = Util.tween

local player = Players.LocalPlayer

local Gauge = {}

local KIND = "MG6"

-- Số luật (bar, bar/giây). Khi nhóm thống nhất thì chuyển vào Config.Task.Minigame
local RULES = {
	MaxBar = 15,
	StartBar = 2,
	Green = { 7, 10 }, -- vùng đạt (phải khớp ảnh đồng hồ)
	RedHigh = 11, -- trên mức này là quá áp
	RiseSpeed = 4.2, -- tốc độ tăng áp khi giữ
	FallSpeed = 3.0, -- tốc độ tụt áp khi thả
	Response = 5, -- kim đổi tốc độ nhanh cỡ nào (càng lớn càng "nhạy")
	Gust = 2.6, -- khí giật ngẫu nhiên tối đa (bar/giây)
	GustEvery = { 0.7, 1.5 }, -- giây giữa hai lần đổi hướng giật
	OverLossPerSecond = 0.5, -- quá áp: tiến độ lùi bấy nhiêu giây mỗi giây
	FallbackNeedSeconds = 8, -- khi Config chưa có MinSeconds.MG6
}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg 1120×600 dùng chung, co giãn bằng 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	GaugeImage = "rbxassetid://126447758744307", -- giukim_gauge 560×560
	NeedleImage = "rbxassetid://110331040431989", -- giukim_needle 40×480, trục ở tâm ảnh
	CapImage = "rbxassetid://73799247496306", -- giukim_cap 64×64
	GlassImage = "rbxassetid://116770462038029", -- giukim_glass 560×560
	BottleImage = "rbxassetid://111753440814254", -- giukim_bottle 220×560
	HandleImage = "rbxassetid://80944944197525", -- giukim_handle 320×80, bản lề ở tâm ảnh
	HissImage = "rbxassetid://89705369320833", -- giukim_hiss 128×64 trắng
	HintImage = "rbxassetid://137367867697039", -- giukim_hint_hold 80×80 trắng
	AnchorPoint = Vector2.new(0.5, 0.5),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, 0),
	MinScale = 0.5,
	Scale = 1.4, -- căng giữa màn hình
	Size = Vector2.new(470, 384),
	Bottle = { X = 24, Y = 50, W = 110, H = 280 },
	HandlePivot = Vector2.new(55, 39), -- bản lề cò trong bình: (110, 78) trên ảnh 2x
	Handle = Vector2.new(160, 40),
	HandlePressed = 12, -- độ xoay khi ấn cò (chúc xuống)
	Hiss = { X = 70, Y = 26, W = 64, H = 32 }, -- khí xì ở đầu van, tính trong bình
	Gauge = { X = 166, Y = 46, Size = 280 },
	Needle = Vector2.new(20, 240),
	Cap = 32,
	NeedleJitter = 0.6, -- độ rung nhẹ của kim (độ)
	BarWidth = 130,
	BarColor = Color3.fromRGB(255, 170, 40),
	DoneColor = Color3.fromRGB(63, 207, 90),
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
local toast: TextLabel
local cardStroke: UIStroke
local doing: TextLabel
local area: TextButton
local needle: ImageLabel
local handle: ImageLabel
local hiss: ImageLabel
local barFill: Frame
local secondsLabel: TextLabel

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local bar = RULES.StartBar
local speed = 0
local gust = 0
local gustGoal = 0
local gustAt = 0
local progress = 0 -- số giây đã giữ trong vùng xanh
local kept: { [string]: number } = {}
local mouseHeld = false
local finishing = false
local toastUntil = 0
local countDone, countMax = 0, 0
local demoCount = 0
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
	img.ScaleType = Enum.ScaleType.Fit
	img.Size = UDim2.fromOffset(size.X, size.Y)
	img.Interactable = false
	img.Parent = parent
	return img
end

local function decimal(n: number): string
	return (string.gsub(string.format("%.1f", n), "%.", ","))
end

local function needSeconds(): number
	local value = (Config.Task.Minigame.MinSeconds :: any)[KIND]
	return if typeof(value) == "number" then value else RULES.FallbackNeedSeconds
end

local function showToast(text: string, color: Color3?, now: number)
	toast.Text = text
	toast.TextColor3 = color or LOOK.TextColor
	toastUntil = now + LOOK.ToastSeconds
end

local function setDoing(title: string, where: string)
	doing.Text = string.format('<b>%s</b><font transparency="%.2f"> · %s</font>', title, LOOK.Muted, where)
end

local function renderBar()
	local need = needSeconds()
	local p = math.clamp(progress / need, 0, 1)
	barFill.Size = UDim2.fromScale(p, 1)
	barFill.BackgroundColor3 = if p >= 1 then LOOK.DoneColor else LOOK.BarColor
	secondsLabel.Text = string.format("%ss", decimal(math.min(progress, need)))
end

-- Tìm node đang tương tác và dòng task của nó để biết tên toà và số bình đã thay
local function readTask(id: string)
	countDone, countMax = 0, 0
	local title, where = "Lock up the block", ""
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
	local row = if tasks and typeof(taskId) == "string" then tasks:FindFirstChild(taskId) else nil
	if row then
		local t = row:GetAttribute("Title")
		if typeof(t) == "string" then
			title = t
		end
		local code = row:GetAttribute("Building")
		if typeof(code) == "string" then
			where = BuildingNames.Get(code)
		end
		local count, max = row:GetAttribute("Count"), row:GetAttribute("CountMax")
		if typeof(count) == "number" and typeof(max) == "number" then
			countDone, countMax = count, max
		end
	end
	if countMax > 0 then
		where = string.format("%s — extinguisher %d/%d", if where ~= "" then where else "Corridor", math.min(countDone + 1, countMax), countMax)
	end
	setDoing(title, if where ~= "" then where else "refill the extinguisher")
end

local function report(id: string, result: string)
	local minigame = controllers.Minigame
	if minigame and minigame.Report then
		minigame.Report(id, result)
	end
end

local function setJump(enabled: boolean)
	local h = humanoid
	if h then
		h:SetStateEnabled(Enum.HumanoidStateType.Jumping, enabled) -- Space dùng để giữ van
	end
end

local function holding(): boolean
	if mouseHeld then
		return true
	end
	local input = controllers.Input
	return input ~= nil and input.IsDown ~= nil and input.IsDown("MinigameHit")
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	mouseHeld = false
	area.Modal = false
	root.Visible = false
	setJump(true)
	if message then
		showToast(message, color, now)
	end
end

local function openGame(id: string, isDemo: boolean)
	open = true
	demo = isDemo
	currentId = id
	finishing = false
	mouseHeld = false
	progress = kept[id] or 0
	bar = RULES.StartBar
	speed = 0
	gust = 0
	gustGoal = 0
	gustAt = 0
	if isDemo then
		countDone, countMax = demoCount, 2
		setDoing("Lock up the block", string.format("West Block — extinguisher %d/2", demoCount + 1))
	else
		readTask(id)
	end
	renderBar()
	hiss.ImageTransparency = 1
	handle.Rotation = 0
	root.Visible = true
	scale.Scale = fitScale.Scale * 0.96
	area.Modal = true -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra để bấm giữ
	setJump(false)
end

local function quit(now: number)
	if not open or finishing then
		return
	end
	kept[currentId] = progress
	if not demo then
		report(currentId, "Fail")
	end
	close(string.format("Left · kept %ss", decimal(progress)), nil, now)
end

local function finish(now: number)
	finishing = true
	mouseHeld = false
	kept[currentId] = nil
	renderBar()
	local doneNow = countDone + 1
	if countMax > 0 then
		showToast(string.format("Extinguisher %d/%d refilled", math.min(doneNow, countMax), countMax), LOOK.OkColor, now)
	else
		showToast("Extinguisher refilled", LOOK.OkColor, now)
	end
	local id = currentId
	if demo then
		demoCount = (demoCount + 1) % 2
		task.delay(1, function()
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
	task.delay(math.max(wait, 0) + 1, function()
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
	kept[currentId] = progress
	task.delay(1, function()
		close("Interrupted · progress kept", LOOK.AlertColor, os.clock())
	end)
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Gauge", look.Size, Vector2.zero, ctx.gui)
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
	panel.SliceScale = 0.5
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
	local exitText = label("ExitText", root, 12)
	exitText.Text = "Exit"
	exitText.TextTransparency = look.Muted
	exitText.TextXAlignment = Enum.TextXAlignment.Right
	exitText.AnchorPoint = Vector2.new(1, 0)
	exitText.Position = UDim2.fromOffset(look.Size.X - 16, 10)
	exitText.Size = UDim2.fromOffset(40, 18)
	keyChip("Q", root, UDim2.fromOffset(look.Size.X - 16 - 40 - 24, 10), 20)
	Util.touchExit(ctx, root, look.Size.X)

	-- Vùng bấm giữ: phủ cả bình và đồng hồ
	area = Instance.new("TextButton")
	area.Name = "HoldArea"
	area.Text = ""
	area.AutoButtonColor = false
	area.BackgroundTransparency = 1
	area.Position = UDim2.fromOffset(12, 40)
	area.Size = UDim2.fromOffset(look.Size.X - 24, look.Gauge.Y + look.Gauge.Size - 34)
	area.ZIndex = 10
	area.Parent = root

	-- Bình chữa cháy + cò bóp + khí xì
	local b = look.Bottle
	local bottle = image("Bottle", look.BottleImage, root, Vector2.new(b.W, b.H))
	bottle.Position = UDim2.fromOffset(b.X, b.Y)
	bottle.ZIndex = 2
	handle = image("Handle", look.HandleImage, root, look.Handle)
	handle.AnchorPoint = Vector2.new(0.5, 0.5)
	handle.Position = UDim2.fromOffset(b.X + look.HandlePivot.X, b.Y + look.HandlePivot.Y)
	handle.ZIndex = 3
	hiss = image("Hiss", look.HissImage, root, Vector2.new(look.Hiss.W, look.Hiss.H))
	hiss.Position = UDim2.fromOffset(b.X + look.Hiss.X, b.Y + look.Hiss.Y)
	hiss.ImageTransparency = 1
	hiss.ZIndex = 4

	-- Đồng hồ: mặt → kim → nắp ốc → kính
	local g = look.Gauge
	local center = Vector2.new(g.X + g.Size / 2, g.Y + g.Size / 2)
	local face = image("Face", look.GaugeImage, root, Vector2.new(g.Size, g.Size))
	face.Position = UDim2.fromOffset(g.X, g.Y)
	face.ZIndex = 2
	needle = image("Needle", look.NeedleImage, root, look.Needle)
	needle.AnchorPoint = Vector2.new(0.5, 0.5)
	needle.Position = UDim2.fromOffset(center.X, center.Y)
	needle.ZIndex = 3
	local cap = image("Cap", look.CapImage, root, Vector2.new(look.Cap, look.Cap))
	cap.AnchorPoint = Vector2.new(0.5, 0.5)
	cap.Position = UDim2.fromOffset(center.X, center.Y)
	cap.ZIndex = 4
	local glass = image("Glass", look.GlassImage, root, Vector2.new(g.Size, g.Size))
	glass.Position = UDim2.fromOffset(g.X, g.Y)
	glass.ZIndex = 5

	-- Hàng dưới: biểu tượng giữ + chữ, thanh tiến độ, số giây
	local fy = g.Y + g.Size + 14
	local hint = image("Hint", look.HintImage, root, Vector2.new(26, 26))
	hint.Position = UDim2.fromOffset(b.X, fy)
	local trackX = look.Size.X - 24 - 50 - look.BarWidth
	local hintText = label("HintText", root)
	hintText.Text = "Hold in the green zone" -- câu dài cũ tràn đè thanh tiến độ
	hintText.Position = UDim2.fromOffset(b.X + 34, fy)
	hintText.Size = UDim2.fromOffset(trackX - 8 - (b.X + 34), 26)
	hintText.TextTruncate = Enum.TextTruncate.AtEnd
	local track = plainFrame("Bar", Vector2.new(look.BarWidth, 8), Vector2.new(trackX, fy + 9), root)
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
	local toastHolder = plainFrame("GaugeToast", Vector2.new(look.Size.X, 28), Vector2.zero, ctx.gui)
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

	local pressed = holding() and not finishing
	handle.Rotation = Util.approach(handle.Rotation, if pressed then LOOK.HandlePressed else 0, 18, dt)

	if not finishing then
		-- khí giật: đổi hướng ngẫu nhiên, chuyển mượt
		if now >= gustAt then
			gustGoal = rng:NextNumber(-RULES.Gust, RULES.Gust)
			gustAt = now + rng:NextNumber(RULES.GustEvery[1], RULES.GustEvery[2])
		end
		gust = Util.approach(gust, gustGoal, 2, dt)
		-- giữ: áp tăng; thả: áp tụt. Tốc độ đổi dần nên kim có quán tính
		local goalSpeed = (if pressed then RULES.RiseSpeed else -RULES.FallSpeed) + gust
		speed = Util.approach(speed, goalSpeed, RULES.Response, dt)
		bar += speed * dt
		if bar <= 0 then
			bar, speed = 0, math.max(speed, 0)
		elseif bar >= RULES.MaxBar then
			bar, speed = RULES.MaxBar, math.min(speed, 0)
		end

		local over = bar > RULES.RedHigh
		if bar >= RULES.Green[1] and bar <= RULES.Green[2] then
			progress += dt
		elseif over then
			progress = math.max(0, progress - RULES.OverLossPerSecond * dt)
		end
		hiss.ImageTransparency = Util.approach(hiss.ImageTransparency, if over then 0.15 + rng:NextNumber() * 0.25 else 1, 12, dt)
		renderBar()
		if progress >= needSeconds() then
			finish(now)
		end
	else
		hiss.ImageTransparency = Util.approach(hiss.ImageTransparency, 1, 12, dt)
	end

	needle.Rotation = -135 + 270 * (bar / RULES.MaxBar) + rng:NextNumber(-LOOK.NeedleJitter, LOOK.NeedleJitter)
end

local function trackHumanoid(character: Model?)
	humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if open then
		setJump(false)
	end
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
			kept[currentId] = progress
			close("Interrupted · progress kept", LOOK.AlertColor, now)
		end
	end
end

function Gauge.Build(ctx: Util.Context)
	build(ctx)
end

function Gauge.Start(ctx: Util.Context)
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
			mouseHeld = true
		end
	end)
	UserInputService.InputEnded:Connect(function(inputObject: InputObject)
		if isPointer(inputObject) then
			mouseHeld = false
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
		command.Name = "GaugeDemoCommand"
		command.PrimaryAlias = "/kim"
		command.Triggered:Connect(function(_source: TextSource, text: string)
			local arg = string.lower(string.match(text, "^%S+%s+(%S+)") or "")
			local now = os.clock()
			if arg == "quai" then
				monsterNear(now)
			elseif open then
				quit(now)
			else
				openGame("demo" .. demoCount, true)
			end
		end)
		command.Parent = TextChatService
	end
end

function Gauge.Render(dt: number, now: number)
	render(dt, now)
end

return Gauge
