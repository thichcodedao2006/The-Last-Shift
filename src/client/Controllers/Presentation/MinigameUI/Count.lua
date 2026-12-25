--!strict
-- Controllers/Presentation/MinigameUI/Count (cụm K7 Trình bày, phía client)
-- Mini game Đếm thùng (MG12) · Rọi đèn pin đếm thùng có dấu X trong kho tối (bước 2 và 3 task Kiểm kê kho,
-- Đêm 2, kho 27).
--   Panel giữa màn hình: dải "Doing" + [Q] Exit → khung kho tối với một lưới thùng → hàng dưới: "Sweep the light,
--   click every crate marked X", số thùng đã đếm.
--   Luật (GDD MG12 "rê đèn pin đếm thùng có dấu X"): vùng sáng đi theo chuột; dấu trên thùng chỉ đọc được khi nằm
--   trong vùng sáng. Bấm thùng có dấu X thì thùng được đếm (viền xanh). Bấm thùng không có X (thùng trơn hoặc thùng
--   chỉ có một vạch chéo "/", dễ nhầm trong tối) thì thùng rung đỏ, khoá thao tác WrongLockSeconds giây, không mất gì.
--   Đếm đủ mọi thùng có X là xong.
--   Thoát (Q hoặc di chuyển) gửi "Fail"; cách xếp kho và các thùng đã đếm giữ ở client cho lần sau.
--   Node có thể ghi đè: MG_SoThung (số thùng có X), MG_ThungNhieu (số thùng chỉ có vạch "/").
-- Chữ hiện cho người chơi bằng tiếng Anh, cỡ tối thiểu 14 px (kể cả tiêu đề: không lấy Title tiếng Việt của TaskDefs). Chưa có ảnh riêng: thùng vẽ bằng Frame, vùng sáng dùng ảnh timdung_spot của Find.
--
-- Nối với server giống Find: InteractMinigame = "MG12" thì mở; xong thì chờ tới InteractEnd rồi Minigame.Report "Done".
-- Bản chơi thử không cần server: lệnh chat /count (mở hoặc đóng), /count monster (giả lập quái tới gần).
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

local Count = {}

local KIND = "MG12"

-- Số luật. Khi nhóm thống nhất thì chuyển vào Config.Task.Minigame
local RULES = {
	Cols = 5,
	Rows = 3,
	Marked = 4, -- số thùng có X (node ghi MG_SoThung thì theo node)
	Decoys = 3, -- số thùng chỉ có vạch "/" (node ghi MG_ThungNhieu thì theo node)
	WrongLockSeconds = 0.5,
}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg dùng chung với Gauge, co giãn bằng 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	SpotImage = "rbxassetid://135849721310256", -- timdung_spot 512×512 của Find
	AnchorPoint = Vector2.new(0.5, 0.5),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, 0),
	MinScale = 0.5,
	Scale = 1.66, -- bằng Shelf (MG7): chữ 14 px thiết kế ≈ 17 px trên cửa sổ Play 1600×770
	Size = Vector2.new(470, 330),
	Store = { X = 16, Y = 40, W = 438, H = 236 }, -- khung kho tối
	Pad = 10, -- khoảng cách giữa các thùng và tới mép khung
	LightRadius = 78, -- bán kính vùng sáng (px)
	SpotSize = 230, -- cỡ ảnh quầng sáng
	DarkFloor = 0.07, -- độ sáng còn lại của thùng ngoài vùng sáng (0 = đen hẳn)
	StoreColor = Color3.fromRGB(10, 10, 12),
	CrateColor = Color3.fromRGB(132, 96, 58),
	PlankColor = Color3.fromRGB(92, 64, 38),
	MarkColor = Color3.fromRGB(236, 232, 220),
	DoneColor = Color3.fromRGB(63, 207, 90),
	TextColor = Color3.fromRGB(241, 241, 238),
	OkColor = Color3.fromRGB(157, 255, 180),
	AlertColor = Color3.fromRGB(255, 138, 122),
	Muted = 0.4,
	Font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	MarkFont = Font.new("rbxasset://fonts/families/PermanentMarker.json"),
	KeyFont = Enum.Font.GothamBold,
	TextSize = 14,
	ToastSeconds = 1.6,
	Demo = true,
}

type Crate = {
	mark: "X" | "/" | "", -- dấu trên thùng
	counted: boolean,
}
type Layout = { crates: { Crate }, need: number }
type CrateView = {
	button: TextButton,
	mark: TextLabel,
	planks: { Frame },
	stroke: UIStroke,
	center: Vector2, -- tâm thùng trong khung thiết kế của panel
	shakeUntil: number,
}

local root: Frame
local scale: UIScale -- scale thật = fitScale × pop (xem Lockpick)
local fitScale: UIScale -- addScaled ghi vào đây; render không được ghi đè
local toast: TextLabel
local cardStroke: UIStroke
local doing: TextLabel
local store: TextButton
local spot: ImageLabel
local countLabel: TextLabel
local views: { CrateView } = {}

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local layout: Layout? = nil
local pointer: Vector2? = nil
local finishing = false
local lockedUntil = 0
local toastUntil = 0
local kept: { [string]: Layout } = {}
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

local function positiveInteger(inst: Instance?, name: string): number?
	local value = if inst then inst:GetAttribute(name) else nil
	return if typeof(value) == "number" and value >= 1 then math.floor(value) else nil
end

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
	local where = "count the marked crates"
	local code = node and node:GetAttribute("Building")
	if typeof(code) == "string" then
		where = "Building " .. code
	end
	setDoing("Warehouse count", where)
end

local function report(id: string, result: "Done" | "Fail")
	local minigame = controllers.Minigame
	if minigame and minigame.Report then
		minigame.Report(id, result)
	end
end

-- Kho mới: xáo dấu X và dấu "/" vào lưới
local function newLayout(marked: number, decoys: number): Layout
	local total = RULES.Cols * RULES.Rows
	marked = math.clamp(marked, 1, total)
	decoys = math.clamp(decoys, 0, total - marked)
	local marks: { "X" | "/" | "" } = {}
	for i = 1, total do
		marks[i] = if i <= marked then "X" elseif i <= marked + decoys then "/" else ""
	end
	for i = total, 2, -1 do
		local j = rng:NextInteger(1, i)
		marks[i], marks[j] = marks[j], marks[i]
	end
	local crates: { Crate } = {}
	for i = 1, total do
		crates[i] = { mark = marks[i], counted = false }
	end
	return { crates = crates, need = marked }
end

local function countedOf(l: Layout): number
	local n = 0
	for _, c in l.crates do
		if c.counted then
			n += 1
		end
	end
	return n
end

local function renderCount()
	local l = layout
	if l == nil then
		return
	end
	local n = countedOf(l)
	countLabel.Text = string.format("%d/%d", n, l.need)
	countLabel.TextColor3 = if n >= l.need then LOOK.DoneColor else LOOK.TextColor
end

-- Đổ dữ liệu kho vào các ô (dấu, viền đã đếm)
local function applyLayout()
	local l = layout
	if l == nil then
		return
	end
	for i, view in views do
		local crate = l.crates[i]
		view.mark.Text = crate.mark
		view.mark.Rotation = if crate.mark == "X" then rng:NextNumber(-12, 12) else rng:NextNumber(-20, 20)
		view.stroke.Color = LOOK.DoneColor
		view.stroke.Transparency = if crate.counted then 0 else 1
		view.shakeUntil = 0
	end
	renderCount()
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	store.Modal = false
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
	lockedUntil = 0
	local node = if isDemo then nil else nodeOf(id)
	local saved = kept[id]
	if saved then
		layout = saved
	else
		local marked = positiveInteger(node, "MG_SoThung") or RULES.Marked
		local decoysValue = if node then node:GetAttribute("MG_ThungNhieu") else nil
		local decoys = if typeof(decoysValue) == "number" and decoysValue >= 0 then math.floor(decoysValue) else RULES.Decoys
		layout = newLayout(marked, decoys)
	end
	if isDemo then
		setDoing("Warehouse count", "Building 27")
	else
		readTask(node)
	end
	applyLayout()
	Audio.Play2D("Mot_DenPin") -- bật đèn pin rọi kho
	root.Visible = true
	scale.Scale = fitScale.Scale * 0.96
	store.Modal = true -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra để rọi và bấm
end

local function quit(now: number)
	if not open or finishing then
		return
	end
	if layout then
		kept[currentId] = layout
	end
	if not demo then
		report(currentId, "Fail")
	end
	close("Exited · counted crates kept", nil, now)
end

local function finish(now: number)
	finishing = true
	kept[currentId] = nil
	local l = layout
	showToast(string.format("Counted %d marked crates", if l then l.need else 0), LOOK.OkColor, now)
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

local function attempt(index: number, now: number)
	local l = layout
	if not open or finishing or l == nil or now < lockedUntil then
		return
	end
	local crate = l.crates[index]
	local view = views[index]
	if crate.counted then
		return
	end
	if crate.mark == "X" then
		crate.counted = true
		Audio.Play2D("Mot_GachPhan")
		view.stroke.Color = LOOK.DoneColor
		view.stroke.Transparency = 0
		renderCount()
		if countedOf(l) >= l.need then
			finish(now)
		end
	else
		lockedUntil = now + RULES.WrongLockSeconds
		Audio.Play2D("Mot_BamSai")
		view.shakeUntil = now + 0.35
		view.stroke.Color = LOOK.AlertColor
		view.stroke.Transparency = 0
		tween(view.stroke, 0.5, { Transparency = 1 }, 0.15, Enum.EasingStyle.Sine)
		showToast(if crate.mark == "/" then "That's not an X" else "No mark on that one", LOOK.AlertColor, now)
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
	if layout then
		kept[currentId] = layout
	end
	task.delay(1, function()
		close("Interrupted · counted crates kept", LOOK.AlertColor, os.clock())
	end)
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Count", look.Size, Vector2.zero, ctx.gui)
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

	-- Khung kho tối
	local s = look.Store
	store = Instance.new("TextButton")
	store.Name = "Store"
	store.Text = ""
	store.AutoButtonColor = false
	store.BackgroundColor3 = look.StoreColor
	store.BackgroundTransparency = 0
	store.Position = UDim2.fromOffset(s.X, s.Y)
	store.Size = UDim2.fromOffset(s.W, s.H)
	store.ClipsDescendants = true
	store.Parent = root
	corner(store, 8)

	-- Quầng sáng (nằm dưới thùng để thùng che lên, chỉ làm sáng nền)
	spot = Instance.new("ImageLabel")
	spot.Name = "Spot"
	spot.Image = look.SpotImage
	spot.BackgroundTransparency = 1
	spot.ScaleType = Enum.ScaleType.Stretch
	spot.AnchorPoint = Vector2.new(0.5, 0.5)
	spot.Size = UDim2.fromOffset(look.SpotSize, look.SpotSize)
	spot.Position = UDim2.fromOffset(s.W / 2, s.H / 2)
	spot.ImageTransparency = 0.55
	spot.Interactable = false
	spot.ZIndex = 1
	spot.Parent = store

	-- Lưới thùng
	local cols, rows, pad = RULES.Cols, RULES.Rows, look.Pad
	local cw = (s.W - pad * (cols + 1)) / cols
	local ch = (s.H - pad * (rows + 1)) / rows
	for r = 1, rows do
		for c = 1, cols do
			local index = (r - 1) * cols + c
			local x = pad + (c - 1) * (cw + pad)
			local y = pad + (r - 1) * (ch + pad)
			local button = Instance.new("TextButton")
			button.Name = "Crate" .. index
			button.Text = ""
			button.AutoButtonColor = false
			button.BackgroundColor3 = look.CrateColor
			button.BackgroundTransparency = 0
			button.Position = UDim2.fromOffset(x, y)
			button.Size = UDim2.fromOffset(cw, ch)
			button.ZIndex = 2
			button.Parent = store
			corner(button, 3)
			local planks: { Frame } = {}
			for p = 1, 2 do
				local plank = plainFrame("Plank" .. p, Vector2.new(cw, 3), Vector2.new(0, ch * p / 3 - 1.5), button)
				plank.BackgroundTransparency = 0
				plank.BackgroundColor3 = look.PlankColor
				plank.ZIndex = 3
				planks[p] = plank
			end
			local mark = Instance.new("TextLabel")
			mark.Name = "Mark"
			mark.BackgroundTransparency = 1
			mark.FontFace = look.MarkFont
			mark.TextSize = math.floor(ch * 0.62)
			mark.TextColor3 = look.MarkColor
			mark.TextTransparency = 1
			mark.Size = UDim2.fromScale(1, 1)
			mark.ZIndex = 4
			mark.Interactable = false
			mark.Parent = button
			local stroke = Instance.new("UIStroke")
			stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			stroke.Thickness = 3
			stroke.Transparency = 1
			stroke.Parent = button
			views[index] = {
				button = button,
				mark = mark,
				planks = planks,
				stroke = stroke,
				center = Vector2.new(s.X + x + cw / 2, s.Y + y + ch / 2),
				shakeUntil = 0,
			}
			button.InputBegan:Connect(function(input: InputObject)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					attempt(index, os.clock())
				end
			end)
		end
	end

	-- Hàng dưới: chữ hướng dẫn, số thùng đã đếm
	local fy = s.Y + s.H + 12
	local hintText = label("HintText", root)
	hintText.Text = "Light up crates · click each X"
	hintText.Position = UDim2.fromOffset(s.X + 4, fy)
	hintText.Size = UDim2.fromOffset(300, 26)
	countLabel = label("CountText", root, 16)
	countLabel.TextXAlignment = Enum.TextXAlignment.Right
	countLabel.Position = UDim2.fromOffset(look.Size.X - 24 - 60, fy)
	countLabel.Size = UDim2.fromOffset(60, 26)

	-- Thông báo ngắn ngay trên mép trên panel, sống cả khi panel đã đóng
	local toastOffset = Vector2.new(look.Offset.X, look.Offset.Y - look.Size.Y * look.AnchorPoint.Y - 8)
	local toastHolder = plainFrame("CountToast", Vector2.new(look.Size.X, 28), Vector2.zero, ctx.gui)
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

-- Toạ độ con trỏ trong khung thiết kế của panel (px), nil nếu chưa có
local function panelPoint(): Vector2?
	local p = pointer
	if p == nil or root.AbsoluteSize.X <= 0 then
		return nil
	end
	return (p - root.AbsolutePosition) / root.AbsoluteSize * LOOK.Size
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

	local s = LOOK.Store
	local at = panelPoint()
	if at then
		spot.Position = UDim2.fromOffset(math.clamp(at.X - s.X, 0, s.W), math.clamp(at.Y - s.Y, 0, s.H))
	end
	local l = layout
	for i, view in views do
		-- độ sáng theo khoảng cách tới con trỏ; ngoài vùng sáng chỉ còn DarkFloor
		local light = 0
		if at then
			local d = (view.center - at).Magnitude
			light = math.clamp(1 - d / LOOK.LightRadius, 0, 1)
			light = light * light * (3 - 2 * light)
		end
		local counted = l ~= nil and l.crates[i].counted
		local k = LOOK.DarkFloor + (1 - LOOK.DarkFloor) * math.max(light, if counted then 0.35 else 0)
		view.button.BackgroundColor3 = Color3.new(0, 0, 0):Lerp(LOOK.CrateColor, k)
		for _, plank in view.planks do
			plank.BackgroundColor3 = Color3.new(0, 0, 0):Lerp(LOOK.PlankColor, k)
		end
		-- dấu chỉ đọc được trong vùng sáng; thùng đã đếm thì dấu hiện màu xanh
		view.mark.TextColor3 = if counted then LOOK.DoneColor else LOOK.MarkColor
		view.mark.TextTransparency = if counted then 0.1 else 1 - light * 0.95
		-- rung khi bấm sai
		local shake = if now < view.shakeUntil then math.sin(now * 60) * 3 else 0
		view.mark.Position = UDim2.fromOffset(shake, 0)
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
			if layout then
				kept[currentId] = layout
			end
			close("Interrupted · counted crates kept", LOOK.AlertColor, now)
		end
	end
end

function Count.Build(ctx: Util.Context)
	build(ctx)
end

function Count.Start(ctx: Util.Context)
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

	UserInputService.InputBegan:Connect(function(inputObject: InputObject)
		local t = inputObject.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			pointer = screenPosition(inputObject)
		end
	end)
	UserInputService.InputChanged:Connect(function(inputObject: InputObject)
		local t = inputObject.UserInputType
		if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
			pointer = screenPosition(inputObject)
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
		command.Name = "CountDemoCommand"
		command.PrimaryAlias = "/count"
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

function Count.Render(dt: number, now: number)
	render(dt, now)
end

return Count
