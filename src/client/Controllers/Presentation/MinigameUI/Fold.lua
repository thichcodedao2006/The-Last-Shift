--!strict
-- Controllers/Presentation/MinigameUI/Fold (cụm K7 Trình bày, phía client)
-- Mini game Gấp chăn (MG11) · Gấp chăn trên giường tầng phòng TĐ9 (bước 2 task Dọn phòng TĐ9, Đêm 2, KTX 25).
--   Panel giữa màn hình: dải "Doing" + [Q] Exit → mặt giường, tấm chăn, mũi tên chỉ hướng vuốt → hàng dưới:
--   hướng dẫn, số lượt đã gấp.
--   Luật (GDD v0.6 MG11): mỗi lượt hiện một mũi tên; giữ chuột trái (hoặc chạm) trên giường và vuốt theo đúng
--   hướng đó thì chăn gấp theo hướng ấy rồi nghỉ một nhịp (RestSeconds). Vuốt sai thì chăn trải lại, gấp lại từ
--   lượt đầu. Đủ số lượt là xong. Đêm 2: 4 lượt, mũi tên hiện suốt lượt; Đêm 3: 6 lượt, mũi tên chỉ hiện
--   HardHintSeconds giây đầu mỗi lượt.
--   Thoát (Q hoặc di chuyển) gửi "Fail"; lượt đang gấp giữ ở client cho lần sau.
--   Node có thể ghi đè: MG_SoLuot (số lượt), MG_GoiYGiay (số giây mũi tên hiện mỗi lượt).
-- Chữ hiện cho người chơi bằng tiếng Anh, cỡ tối thiểu 14 px. Chưa có ảnh riêng: giường, chăn, mũi tên vẽ bằng Frame.
--
-- Nối với server giống Count: InteractMinigame = "MG11" thì mở; xong thì chờ tới InteractEnd rồi Minigame.Report "Done".
-- Bản chơi thử không cần server: lệnh chat /fold (mở hoặc đóng), /fold hard (bản khó), /fold monster.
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

local Fold = {}

local KIND = "MG11"

-- Số luật. Khi nhóm thống nhất thì chuyển vào Config.Task.Minigame
local RULES = {
	Rounds = 4, -- Đêm 2 (GDD)
	HardRounds = 6, -- Đêm 3
	HardHintSeconds = 0.65, -- Đêm 3: mũi tên chỉ hiện bấy nhiêu giây đầu lượt
	RestSeconds = 0.35, -- nghỉ một nhịp sau mỗi lần gấp đúng
	WrongLockSeconds = 0.5,
	SwipeMin = 28, -- px màn hình: vuốt ngắn hơn bấy nhiêu thì không tính
}

-- Âm (AudioDefs). Chưa có file thì Audio bỏ qua, game vẫn chạy
local SOUND = {
	Fold = "Mot_GapChan",
	Wrong = "Mot_BamSai",
}

type Dir = "Up" | "Down" | "Left" | "Right"
local ROTATION: { [Dir]: number } = { Right = 0, Down = 90, Left = 180, Up = 270 }

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg dùng chung với Gauge, co giãn bằng 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	AnchorPoint = Vector2.new(0.5, 0.5),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, 0),
	MinScale = 0.5,
	Scale = 1.66, -- bằng Shelf, Count, Tune
	Size = Vector2.new(470, 330),
	Bed = { X = 16, Y = 40, W = 438, H = 236 }, -- mặt giường (cũng là vùng vuốt)
	Blanket = { X = 34, Y = 26, W = 370, H = 184 }, -- chăn trải phẳng, tính trong mặt giường
	BedColor = Color3.fromRGB(58, 64, 52),
	SheetColor = Color3.fromRGB(196, 196, 184),
	BlanketColor = Color3.fromRGB(98, 112, 70),
	StripeColor = Color3.fromRGB(78, 90, 56),
	ArrowColor = Color3.fromRGB(255, 214, 90),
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

type Plan = { dirs: { Dir }, round: number, hard: boolean, hintSeconds: number? }

local root: Frame
local scale: UIScale -- scale thật = fitScale × pop (xem Lockpick)
local fitScale: UIScale -- addScaled ghi vào đây; render không được ghi đè
local toast: TextLabel
local cardStroke: UIStroke
local doing: TextLabel
local bed: TextButton
local blanket: Frame
local arrow: Frame
local countLabel: TextLabel

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local plan: Plan? = nil
local finishing = false
local lockedUntil = 0
local roundStartedAt = 0
local toastUntil = 0
local shakeUntil = 0
local swipeFrom: Vector2? = nil
local kept: { [string]: Plan } = {}
local humanoid: Humanoid? = nil
local controllers: { [string]: any } = {}
local rng = Random.new()

local function label(name: string, parent: Instance, size: number?): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.FontFace = LOOK.Font
	t.TextSize = math.max(size or LOOK.TextSize, 14)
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

local function nodeOf(id: string): Instance?
	for _, inst in CollectionService:GetTagged("Interactable") do
		if inst:GetAttribute("InteractId") == id then
			return inst
		end
	end
	return nil
end

local function nightNumber(): number
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	local n = nightState and nightState:GetAttribute("Night")
	return if typeof(n) == "number" then n else 1
end

local function readTask(node: Instance?)
	-- Tiêu đề tiếng Anh ghi ngay ở đây (Title trong TaskDefs có thể còn tiếng Việt); toà và phòng chỉ ghi mã
	local where = "bunk bed"
	local code = node and node:GetAttribute("Building")
	local room = node and node:GetAttribute("Phong")
	if typeof(code) == "string" then
		where = "Building " .. code .. (if typeof(room) == "string" and room ~= "" then " · room " .. room else "")
	end
	setDoing("Fold the blanket", where)
end

local function report(id: string, result: "Done" | "Fail")
	local minigame = controllers.Minigame
	if minigame and minigame.Report then
		minigame.Report(id, result)
	end
end

-- Chuỗi hướng: xen kẽ ngang và dọc để chăn gấp gọn dần (gấp 2 lần liền một chiều thì chăn thành dải quá mảnh)
local function newPlan(rounds: number, hard: boolean, hintSeconds: number?): Plan
	local dirs: { Dir } = {}
	local horizontal = rng:NextNumber() < 0.5
	for i = 1, rounds do
		if horizontal then
			dirs[i] = if rng:NextNumber() < 0.5 then "Left" else "Right"
		else
			dirs[i] = if rng:NextNumber() < 0.5 then "Up" else "Down"
		end
		horizontal = not horizontal
	end
	return { dirs = dirs, round = 1, hard = hard, hintSeconds = hintSeconds }
end

-- Khung chăn sau `folds` lần gấp đầu của kế hoạch (tính trong mặt giường)
local function blanketRect(p: Plan, folds: number): (number, number, number, number)
	local b = LOOK.Blanket
	local x, y, w, h = b.X, b.Y, b.W, b.H
	for i = 1, folds do
		local dir = p.dirs[i]
		if dir == "Right" then
			x += w / 2 -- mép trái lật sang phải
			w /= 2
		elseif dir == "Left" then
			w /= 2 -- mép phải lật sang trái
		elseif dir == "Down" then
			y += h / 2 -- mép trên lật xuống
			h /= 2
		else
			h /= 2 -- mép dưới lật lên
		end
	end
	return x, y, w, h
end

local function placeBlanket(animate: boolean)
	local p = plan
	if p == nil then
		return
	end
	local x, y, w, h = blanketRect(p, p.round - 1)
	local goal = { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h) }
	if animate then
		tween(blanket, 0.22, goal)
	else
		blanket.Position = goal.Position
		blanket.Size = goal.Size
	end
end

local function renderCount()
	local p = plan
	if p == nil then
		return
	end
	local done = math.min(p.round - 1, #p.dirs)
	countLabel.Text = string.format("%d/%d", done, #p.dirs)
	countLabel.TextColor3 = if done >= #p.dirs then LOOK.DoneColor else LOOK.TextColor
end

local function showArrow()
	local p = plan
	if p == nil or p.dirs[p.round] == nil then
		arrow.Visible = false
		return
	end
	local x, y, w, h = blanketRect(p, p.round - 1)
	arrow.Position = UDim2.fromOffset(x + w / 2, y + h / 2) -- mũi tên nằm giữa phần chăn còn lại
	arrow.Rotation = ROTATION[p.dirs[p.round]]
	arrow.Visible = true
	roundStartedAt = os.clock()
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	swipeFrom = nil
	bed.Modal = false
	root.Visible = false
	if message then
		showToast(message, color, now)
	end
end

local function openGame(id: string, isDemo: boolean, forceHard: boolean?)
	open = true
	demo = isDemo
	currentId = id
	finishing = false
	lockedUntil = 0
	swipeFrom = nil
	local node = if isDemo then nil else nodeOf(id)
	local saved = kept[id]
	if saved then
		plan = saved
	else
		local hard = forceHard == true or nightNumber() >= 3
		local roundsValue = if node then node:GetAttribute("MG_SoLuot") else nil
		local rounds = if typeof(roundsValue) == "number" and roundsValue >= 1
			then math.floor(roundsValue)
			elseif hard then RULES.HardRounds
			else RULES.Rounds
		local hintValue = if node then node:GetAttribute("MG_GoiYGiay") else nil
		local hint = if typeof(hintValue) == "number" and hintValue > 0 then hintValue elseif hard then RULES.HardHintSeconds else nil
		plan = newPlan(rounds, hard, hint)
	end
	if isDemo then
		setDoing("Fold the blanket", "Building 25 · room 203")
	else
		readTask(node)
	end
	placeBlanket(false)
	renderCount()
	showArrow()
	root.Visible = true
	scale.Scale = fitScale.Scale * 0.96
	bed.Modal = true -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra để vuốt
end

local function quit(now: number)
	if not open or finishing then
		return
	end
	if plan then
		kept[currentId] = plan
	end
	if not demo then
		report(currentId, "Fail")
	end
	close("Exited · folds kept", nil, now)
end

local function finish(now: number)
	finishing = true
	arrow.Visible = false
	kept[currentId] = nil
	showToast("Blanket folded", LOOK.OkColor, now)
	local id = currentId
	if demo then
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

local function swiped(dir: Dir, now: number)
	local p = plan
	if not open or finishing or p == nil or now < lockedUntil then
		return
	end
	if p.dirs[p.round] == dir then
		Audio.Play2D(SOUND.Fold)
		p.round += 1
		placeBlanket(true)
		renderCount()
		if p.round > #p.dirs then
			finish(now)
			return
		end
		-- nghỉ một nhịp rồi mới hiện mũi tên kế
		arrow.Visible = false
		lockedUntil = now + RULES.RestSeconds
		local id = currentId
		task.delay(RULES.RestSeconds, function()
			if open and currentId == id and plan == p and not finishing then
				showArrow()
			end
		end)
	else
		-- sai: chăn trải lại, gấp lại từ đầu (GDD)
		Audio.Play2D(SOUND.Wrong)
		p.round = 1
		lockedUntil = now + RULES.WrongLockSeconds
		shakeUntil = now + 0.35
		placeBlanket(true)
		renderCount()
		arrow.Visible = false
		showToast("Wrong way · start again", LOOK.AlertColor, now)
		local id = currentId
		task.delay(RULES.WrongLockSeconds, function()
			if open and currentId == id and plan == p and not finishing then
				showArrow()
			end
		end)
	end
end

local function monsterNear(now: number)
	if not open or finishing then
		return
	end
	cardStroke.Color = LOOK.AlertColor
	cardStroke.Transparency = 0
	tween(cardStroke, 0.25, { Transparency = 1 }, 0, Enum.EasingStyle.Sine)
	showToast("Something is coming...", LOOK.AlertColor, now)
	if plan then
		kept[currentId] = plan
	end
	task.delay(1, function()
		close("Interrupted · folds kept", LOOK.AlertColor, os.clock())
	end)
end

-- Mũi tên chỉ sang phải; xoay cả khung theo hướng (Rotation áp cho mọi con)
local function buildArrow(parent: Instance): Frame
	local size = 96
	local holder = plainFrame("Arrow", Vector2.new(size, size), Vector2.zero, parent)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.ZIndex = 6
	local shaft = plainFrame("Shaft", Vector2.new(72, 10), Vector2.new(10, size / 2 - 5), holder)
	shaft.BackgroundTransparency = 0
	shaft.BackgroundColor3 = LOOK.ArrowColor
	shaft.ZIndex = 6
	corner(shaft, 5)
	for i, angle in { 40, -40 } do
		local head = plainFrame("Head" .. i, Vector2.new(36, 10), Vector2.zero, holder)
		-- Rotation xoay quanh tâm khung, nên đặt tâm lùi về sau mũi một nửa chiều dài để đầu vạch chạm đúng mũi
		local r = math.rad(angle)
		head.AnchorPoint = Vector2.new(0.5, 0.5)
		head.Position = UDim2.fromOffset(84 - math.cos(r) * 16, size / 2 - math.sin(r) * 16)
		head.Rotation = angle
		head.BackgroundTransparency = 0
		head.BackgroundColor3 = LOOK.ArrowColor
		head.ZIndex = 6
		corner(head, 5)
	end
	return holder
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Fold", look.Size, Vector2.zero, ctx.gui)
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

	-- Mặt giường: vùng vuốt
	local g = look.Bed
	bed = Instance.new("TextButton")
	bed.Name = "Bed"
	bed.Text = ""
	bed.AutoButtonColor = false
	bed.BackgroundColor3 = look.BedColor
	bed.BackgroundTransparency = 0
	bed.Position = UDim2.fromOffset(g.X, g.Y)
	bed.Size = UDim2.fromOffset(g.W, g.H)
	bed.ClipsDescendants = true
	bed.Parent = root
	corner(bed, 8)
	local b = look.Blanket
	local sheet = plainFrame("Sheet", Vector2.new(b.W + 16, b.H + 16), Vector2.new(b.X - 8, b.Y - 8), bed)
	sheet.BackgroundTransparency = 0
	sheet.BackgroundColor3 = look.SheetColor
	sheet.Interactable = false
	corner(sheet, 4)

	blanket = plainFrame("Blanket", Vector2.new(b.W, b.H), Vector2.new(b.X, b.Y), bed)
	blanket.BackgroundTransparency = 0
	blanket.BackgroundColor3 = look.BlanketColor
	blanket.ClipsDescendants = true
	blanket.ZIndex = 2
	blanket.Interactable = false
	corner(blanket, 4)
	local blanketStroke = Instance.new("UIStroke")
	blanketStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	blanketStroke.Color = look.StripeColor
	blanketStroke.Thickness = 2
	blanketStroke.Parent = blanket
	for i = 1, 2 do
		local stripe = Instance.new("Frame")
		stripe.Name = "Stripe" .. i
		stripe.BorderSizePixel = 0
		stripe.BackgroundColor3 = look.StripeColor
		stripe.Size = UDim2.new(1, 0, 0, 6)
		stripe.Position = UDim2.new(0, 0, i / 3, -3)
		stripe.ZIndex = 3
		stripe.Parent = blanket
	end

	arrow = buildArrow(bed)
	arrow.Visible = false

	-- Hàng dưới: hướng dẫn, số lượt
	local fy = g.Y + g.H + 12
	local hintText = label("HintText", root)
	hintText.Text = "Swipe the way the arrow points"
	hintText.Position = UDim2.fromOffset(g.X + 4, fy)
	hintText.Size = UDim2.fromOffset(320, 26)
	countLabel = label("CountText", root, 16)
	countLabel.TextXAlignment = Enum.TextXAlignment.Right
	countLabel.Position = UDim2.fromOffset(look.Size.X - 24 - 60, fy)
	countLabel.Size = UDim2.fromOffset(60, 26)

	-- Thông báo ngắn ngay trên mép trên panel, sống cả khi panel đã đóng
	local toastOffset = Vector2.new(look.Offset.X, look.Offset.Y - look.Size.Y * look.AnchorPoint.Y - 8)
	local toastHolder = plainFrame("FoldToast", Vector2.new(look.Size.X, 28), Vector2.zero, ctx.gui)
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

	-- Đêm 3: mũi tên chỉ hiện vài phần giây đầu lượt
	local p = plan
	if p and p.hintSeconds and arrow.Visible and now - roundStartedAt > p.hintSeconds then
		arrow.Visible = false
	end
	-- rung giường khi sai
	local g = LOOK.Bed
	if now < shakeUntil then
		bed.Position = UDim2.fromOffset(g.X + math.sin(now * 60) * 4, g.Y)
	elseif bed.Position.X.Offset ~= g.X then
		bed.Position = UDim2.fromOffset(g.X, g.Y)
	end
end

local function trackHumanoid(character: Model?)
	humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
end

-- Toạ độ con trỏ trên màn hình (chỉ dùng hiệu số, nên không cần đổi sang khung panel)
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
			if plan then
				kept[currentId] = plan
			end
			close("Interrupted · folds kept", LOOK.AlertColor, now)
		end
	end
end

function Fold.Build(ctx: Util.Context)
	build(ctx)
end

function Fold.Start(ctx: Util.Context)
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

	bed.InputBegan:Connect(function(inputObject: InputObject)
		if open and not finishing and isPointer(inputObject) then
			swipeFrom = screenPosition(inputObject)
		end
	end)
	UserInputService.InputEnded:Connect(function(inputObject: InputObject)
		local from = swipeFrom
		if from == nil or not isPointer(inputObject) then
			return
		end
		swipeFrom = nil
		local delta = screenPosition(inputObject) - from
		if delta.Magnitude < RULES.SwipeMin then
			return
		end
		local dir: Dir = if math.abs(delta.X) >= math.abs(delta.Y)
			then (if delta.X > 0 then "Right" else "Left")
			else (if delta.Y > 0 then "Down" else "Up")
		swiped(dir, os.clock())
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
		command.Name = "FoldDemoCommand"
		command.PrimaryAlias = "/fold"
		command.Triggered:Connect(function(_source: TextSource, text: string)
			local arg = string.lower(string.match(text, "^%S+%s+(%S+)") or "")
			local now = os.clock()
			if arg == "monster" then
				monsterNear(now)
			elseif open then
				quit(now)
			else
				kept["demo"] = nil
				openGame("demo", true, arg == "hard")
			end
		end)
		command.Parent = TextChatService
	end
end

function Fold.Render(dt: number, now: number)
	render(dt, now)
end

return Fold
