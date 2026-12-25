--!strict
-- Controllers/Presentation/MinigameUI/Pull (cụm K7 Trình bày, phía client)
-- Mini game Kéo cần (MG5) · Kéo cầu dao tắt đèn pha (bước 2 của task phụ Tắt đèn pha).
--   Panel căng giữa màn hình: dải "Đang làm" + [Q] Thoát → hộp điện có cầu dao sứ, tay gạt trượt trong rãnh dọc,
--   đèn báo đỏ góc trên → hàng dưới: biểu tượng kéo + "Pull the lever".
--   Luật (bản web đã duyệt): giữ chuột trái vào tay gạt và kéo thẳng xuống. Tay gạt nặng, trượt tối đa
--   RULES.Speed px/giây; giữa rãnh có khấc kẹt: phải kéo chuột vượt khấc và giữ một lúc mới qua (toé lửa).
--   Thả tay thì lò xo kéo ngược lên (đã qua khấc thì khấc giữ lại). Tới đáy: tia lửa bung, đèn báo tắt, xong.
--   Thoát (Q hoặc di chuyển) gửi "Fail", tay gạt về vị trí bật.
--
-- Nối với server giống Twist: InteractMinigame = "MG5" thì mở; xong thì chờ tới InteractEnd rồi Minigame.Report "Done".
-- Bản chơi thử không cần server: lệnh chat /keo (mở hoặc đóng), /keo quai (giả lập quái tới gần),
-- /keo den <x> <y> (dời đèn báo để căn với lỗ đui, in ra số cần ghi vào LOOK.Lamp).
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

local corner = Util.corner
local plainFrame = Util.plainFrame
local tween = Util.tween

local player = Players.LocalPlayer

local Pull = {}

local KIND = "MG5"

-- Số luật (bản web đã duyệt; px trong hộp điện 300×380). Khi nhóm thống nhất thì chuyển vào Config
local RULES = {
	Travel = 200, -- quãng trượt của tay gạt
	Speed = 75, -- px/giây tối đa: 200 px + khấc ≈ 3 giây (Config.Task.Minigame.MinSeconds.MG5)
	Notch = 100, -- khấc kẹt
	NotchPull = 30, -- phải kéo chuột vượt khấc bấy nhiêu px
	NotchHold = 0.45, -- giữ lực bấy nhiêu giây thì qua khấc
	Spring = 50, -- px/giây lò xo kéo ngược lên khi thả tay
	LeaveJaws = 30, -- trượt quá bấy nhiêu px thì chấu rời ngàm (toé lửa nhỏ)
}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg 1120×600 dùng chung, co giãn bằng 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	BoxImage = "rbxassetid://79088482224219", -- keocan_box 600×760
	BaseImage = "rbxassetid://112466635246691", -- keocan_base 240×670
	LeverImage = "rbxassetid://79307895189218", -- keocan_lever 160×176
	LampImage = "rbxassetid://72727151030901", -- keocan_lamp 48×48 trắng
	GlowImage = "rbxassetid://138767557397262", -- keocan_glow 128×128 trắng
	SparkImage = "rbxassetid://137016796641121", -- keocan_spark 64×64 trắng
	HintImage = "rbxassetid://124001898900344", -- keocan_hintpull 80×80 trắng
	AnchorPoint = Vector2.new(0.5, 0.5),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, 0),
	MinScale = 0.5,
	Scale = 1.4, -- căng giữa màn hình
	Size = Vector2.new(340, 460),
	Box = { X = 20, Y = 40, W = 300, H = 380 },
	-- Toạ độ trong hộp điện (px hiển thị = px Figma ÷ 2)
	Base = { X = 90, Y = 30, W = 120, H = 335 },
	Lever = { X = 110, Y = 52, W = 80, H = 88 }, -- vị trí bật; code dịch thẳng xuống
	Lamp = Vector2.new(273, 48), -- tâm lỗ đui: góc (520, 70) + nửa cỡ 52 trên ảnh 2x → (546, 96) ÷ 2
	LampSize = 24,
	GlowSize = 64,
	Jaws = { Vector2.new(135, 60), Vector2.new(165, 60) }, -- chỗ chấu rời ngàm
	SparkCount = 28,
	SparkColors = { Color3.fromRGB(255, 210, 122), Color3.fromRGB(255, 243, 196), Color3.fromRGB(255, 170, 60) },
	LampOn = Color3.fromRGB(255, 74, 58),
	LampOff = Color3.fromRGB(58, 36, 34),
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

type Spark = { img: ImageLabel, pos: Vector2, vel: Vector2, life: number, max: number, size: number }

local root: Frame
local scale: UIScale -- scale thật = fitScale × pop (xem Lockpick)
local fitScale: UIScale -- addScaled ghi vào đây; render không được ghi đè
local toast: TextLabel
local cardStroke: UIStroke
local doing: TextLabel
local box: TextButton
local lever: ImageLabel
local lamp: ImageLabel
local glow: ImageLabel
local sparkPool: { ImageLabel } = {}
local sparkNext = 1
local sparks: { Spark } = {}

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local pos = 0
local target = 0
local grab = 0
local dragging = false
local pointer: Vector2? = nil
local notchPassed = false
local strain = 0
local leftJaws = false
local finishing = false
local toastUntil = 0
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

local function showToast(text: string, color: Color3?, now: number)
	toast.Text = text
	toast.TextColor3 = color or LOOK.TextColor
	toastUntil = now + LOOK.ToastSeconds
end

local function setDoing(title: string, where: string)
	doing.Text = string.format('<b>%s</b><font transparency="%.2f"> · %s</font>', title, LOOK.Muted, where)
end

local function setLamp(on: boolean)
	lamp.ImageColor3 = if on then LOOK.LampOn else LOOK.LampOff
	glow.Visible = on
end

local function placeLever(offsetX: number)
	lever.Position = UDim2.fromOffset(LOOK.Lever.X + offsetX, LOOK.Lever.Y + pos)
end

-- Tia lửa bắn ra từ hai ngàm
local function spawnSparks(count: number, big: boolean)
	for i = 1, count do
		local img = sparkPool[sparkNext]
		sparkNext = sparkNext % #sparkPool + 1
		local jaw = LOOK.Jaws[(i - 1) % #LOOK.Jaws + 1]
		local angle = rng:NextNumber(0, math.pi * 2)
		local speed = rng:NextNumber(40, if big then 200 else 120)
		local spark: Spark = {
			img = img,
			pos = jaw + Vector2.new(rng:NextNumber(-4, 4), rng:NextNumber(-4, 4)),
			vel = Vector2.new(math.cos(angle) * speed, math.sin(angle) * speed - 40),
			life = 0,
			max = rng:NextNumber(0.3, 0.7),
			size = rng:NextNumber(8, 16),
		}
		img.ImageColor3 = LOOK.SparkColors[rng:NextInteger(1, #LOOK.SparkColors)]
		img.Rotation = rng:NextNumber(0, 360)
		img.Visible = true
		-- ô trong pool đang được dùng thì bỏ tia cũ
		for j = #sparks, 1, -1 do
			if sparks[j].img == img then
				table.remove(sparks, j)
			end
		end
		table.insert(sparks, spark)
	end
end

-- Tìm node đang tương tác và dòng task của nó để biết tên toà
local function readTask(id: string)
	local title, where = "Turn off the floodlights", "breaker"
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
			where = BuildingNames.Get(code) .. " — breaker"
		end
	end
	setDoing(title, where)
end

local function report(id: string, result: string)
	local minigame = controllers.Minigame
	if minigame and minigame.Report then
		minigame.Report(id, result)
	end
end

local function resetLever()
	pos = 0
	target = 0
	notchPassed = false
	strain = 0
	leftJaws = false
	placeLever(0)
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	dragging = false
	box.Modal = false
	root.Visible = false
	if not finishing then
		resetLever() -- thoát thì tay gạt về vị trí bật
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
	resetLever()
	setLamp(true)
	if isDemo then
		setDoing("Turn off the floodlights", "Grenade Range — breaker")
	else
		readTask(id)
	end
	root.Visible = true
	scale.Scale = fitScale.Scale * 0.96
	box.Modal = true -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra để kéo
end

local function quit(now: number)
	if not open or finishing then
		return
	end
	if not demo then
		report(currentId, "Fail")
	end
	close("Left", nil, now)
end

local function finish()
	finishing = true
	dragging = false
	pos = RULES.Travel
	placeLever(0)
	spawnSparks(24, true)
	setLamp(false)
	task.delay(0.25, function()
		showToast("Floodlights off", LOOK.OkColor, os.clock())
	end)
	local id = currentId
	if demo then
		task.delay(1.3, function()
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
	task.delay(math.max(wait, 0) + 1.3, function()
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
	task.delay(1, function()
		close("Interrupted", LOOK.AlertColor, os.clock())
	end)
end

-- Toạ độ dọc của con trỏ trong hộp điện (px hiển thị)
local function pointerY(): number?
	local p = pointer
	if p == nil or box.AbsoluteSize.Y <= 0 then
		return nil
	end
	return (p.Y - box.AbsolutePosition.Y) / box.AbsoluteSize.Y * LOOK.Box.H
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Pull", look.Size, Vector2.zero, ctx.gui)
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

	-- Hộp điện là nút để bắt chuột; bên trong: ảnh hộp → đế sứ → tay gạt → đèn báo → tia lửa
	local b = look.Box
	box = Instance.new("TextButton")
	box.Name = "Box"
	box.Text = ""
	box.AutoButtonColor = false
	box.BackgroundTransparency = 1
	box.Position = UDim2.fromOffset(b.X, b.Y)
	box.Size = UDim2.fromOffset(b.W, b.H)
	box.Parent = root
	local boxImage = image("Image", look.BoxImage, box, Vector2.new(b.W, b.H))
	boxImage.ScaleType = Enum.ScaleType.Stretch

	local base = image("Base", look.BaseImage, box, Vector2.new(look.Base.W, look.Base.H))
	base.Position = UDim2.fromOffset(look.Base.X, look.Base.Y)
	base.ZIndex = 2
	lever = image("Lever", look.LeverImage, box, Vector2.new(look.Lever.W, look.Lever.H))
	lever.ZIndex = 3
	placeLever(0)

	glow = image("Glow", look.GlowImage, box, Vector2.new(look.GlowSize, look.GlowSize))
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromOffset(look.Lamp.X, look.Lamp.Y)
	glow.ImageColor3 = look.LampOn
	glow.ImageTransparency = 0.2
	glow.ZIndex = 4
	lamp = image("Lamp", look.LampImage, box, Vector2.new(look.LampSize, look.LampSize))
	lamp.AnchorPoint = Vector2.new(0.5, 0.5)
	lamp.Position = UDim2.fromOffset(look.Lamp.X, look.Lamp.Y)
	lamp.ZIndex = 5

	for i = 1, look.SparkCount do
		local s = image("Spark" .. i, look.SparkImage, box, Vector2.new(12, 12))
		s.AnchorPoint = Vector2.new(0.5, 0.5)
		s.Visible = false
		s.ZIndex = 6
		sparkPool[i] = s
	end

	-- Hàng dưới: biểu tượng kéo + "Pull the lever"
	local fy = b.Y + b.H + 10
	local hint = image("Hint", look.HintImage, root, Vector2.new(26, 26))
	hint.Position = UDim2.fromOffset(b.X, fy)
	local hintText = label("HintText", root)
	hintText.Text = "Pull the lever"
	hintText.Position = UDim2.fromOffset(b.X + 34, fy)
	hintText.Size = UDim2.fromOffset(160, 26)

	-- Thông báo ngắn ngay trên mép trên panel, sống cả khi panel đã đóng
	local toastOffset = Vector2.new(look.Offset.X, look.Offset.Y - look.Size.Y * look.AnchorPoint.Y - 8)
	local toastHolder = plainFrame("PullToast", Vector2.new(look.Size.X, 28), Vector2.zero, ctx.gui)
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

	-- Tia lửa bay và rơi (chạy cả lúc vừa xong)
	for i = #sparks, 1, -1 do
		local s = sparks[i]
		s.life += dt
		if s.life >= s.max then
			s.img.Visible = false
			table.remove(sparks, i)
		else
			s.vel += Vector2.new(0, 260 * dt)
			s.pos += s.vel * dt
			local k = 1 - s.life / s.max
			s.img.Position = UDim2.fromOffset(s.pos.X, s.pos.Y)
			s.img.Size = UDim2.fromOffset(s.size * k, s.size * k)
		end
	end

	if not open then
		return
	end
	scale.Scale = Util.approach(scale.Scale, fitScale.Scale, 14, dt)

	local h = humanoid
	if h and h.MoveDirection.Magnitude > 0.1 and not finishing then
		quit(now)
		return
	end
	if finishing then
		return
	end

	local stuck = false
	if dragging then
		local y = pointerY()
		if y then
			target = math.max(0, y - grab)
		end
		local goal = math.min(target, RULES.Travel)
		-- khấc kẹt: dừng ở Notch cho tới khi kéo vượt đủ lâu
		if not notchPassed and goal > RULES.Notch and pos >= RULES.Notch - 0.01 then
			goal = RULES.Notch
			if target >= RULES.Notch + RULES.NotchPull then
				stuck = true
				strain += dt
				if rng:NextNumber() < 0.5 then
					spawnSparks(1, false)
				end
				if strain >= RULES.NotchHold then
					notchPassed = true
					strain = 0
					spawnSparks(10, false)
				end
			else
				strain = math.max(0, strain - dt)
			end
		end
		local step = RULES.Speed * dt
		pos += math.clamp(goal - pos, -step, step)
		if pos >= RULES.Travel - 0.01 then
			finish()
			return
		end
	else
		-- lò xo kéo ngược lên; đã qua khấc thì khấc giữ lại
		local floor = if notchPassed then RULES.Notch else 0
		pos = math.max(floor, pos - RULES.Spring * dt)
		strain = 0
	end

	-- chấu rời ngàm lần đầu: toé lửa nhỏ
	if not leftJaws and pos > RULES.LeaveJaws then
		leftJaws = true
		spawnSparks(6, false)
	elseif pos < 10 then
		leftJaws = false
	end

	placeLever(if stuck then rng:NextNumber(-1.5, 1.5) else 0)
end

local function trackHumanoid(character: Model?)
	humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
end

local function isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

local function screenPosition(input: InputObject): Vector2
	if input.UserInputType == Enum.UserInputType.Touch then
		local inset = GuiService:GetGuiInset()
		return Vector2.new(input.Position.X, input.Position.Y) + inset
	end
	return UserInputService:GetMouseLocation()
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
			close("Interrupted", LOOK.AlertColor, now)
		end
	end
end

function Pull.Build(ctx: Util.Context)
	build(ctx)
end

function Pull.Start(ctx: Util.Context)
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

	box.InputBegan:Connect(function(inputObject: InputObject)
		if not open or finishing or not isPointer(inputObject) then
			return
		end
		pointer = screenPosition(inputObject)
		local y = pointerY()
		grab = if y then y - pos else 0 -- nắm ở đâu thì giữ khoảng cách đó
		target = pos
		dragging = true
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
		command.Name = "PullDemoCommand"
		command.PrimaryAlias = "/keo"
		command.Triggered:Connect(function(_source: TextSource, text: string)
			local arg = string.lower(string.match(text, "^%S+%s+(%S+)") or "")
			local now = os.clock()
			local lx, ly = string.match(text, "^%S+%s+den%s+(%-?[%d%.]+)%s+(%-?[%d%.]+)")
			if lx and ly then
				-- chỉnh tạm vị trí đèn báo để căn với lỗ đui: /keo den <x> <y> (px trong hộp 300×380)
				local at = UDim2.fromOffset(tonumber(lx) :: number, tonumber(ly) :: number)
				lamp.Position = at
				glow.Position = at
				print(string.format("[Pull] Lamp = Vector2.new(%s, %s)", lx, ly))
			elseif arg == "quai" then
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

function Pull.Render(dt: number, now: number)
	render(dt, now)
end

return Pull
