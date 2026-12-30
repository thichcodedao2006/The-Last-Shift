--!strict
-- Controllers/Presentation/MinigameUI/Papers (cụm K7 Trình bày, phía client)
-- Mini game Soát giấy tờ (MG10) · Đối chiếu sổ cấp phát (bước 4 task Soát hồ sơ, Đêm 2, kho quân trang 30).
--   Panel giữa màn hình: dải "Doing" + [Q] Exit → mặt bàn, một tờ phiếu cấp phát ở giữa, hai nút bên phải
--   (STAMP, SET ASIDE) → hàng dưới: hướng dẫn, số tờ đã soát.
--   Luật (GDD v0.6 MG10): mỗi tờ có hai ô ký ("Issued by", "Received by"). Đủ 2 chữ ký thì đóng dấu (STAMP),
--   thiếu chữ ký thì gạt ra (SET ASIDE). Đúng thì tờ đi và tờ kế hiện ra; sai thì tờ ở lại, rung đỏ, khoá thao tác
--   WrongLockSeconds giây, không mất gì. Soát hết SheetCount tờ là xong.
--   Tờ phiếu luôn đọc được (Tiến 30/12: trước đó phải rọi đúng chỗ mới thấy, đưa chuột sang nút là màn hình đen thui);
--   quầng đèn pin đi theo chuột chỉ làm chữ quanh đó rõ thêm.
--   Khó (Đêm 3, hoặc node MG_KhoNhin = true): chữ ký mờ, và ô thiếu chữ ký có thể chỉ có một chấm mực làm mồi.
--   Thoát (Q hoặc di chuyển) gửi "Fail"; xấp phiếu và số tờ đã soát giữ ở client cho lần sau.
--   Node có thể ghi đè: MG_SoTo (số tờ), MG_KhoNhin (bật chế độ khó).
-- Chữ hiện cho người chơi bằng tiếng Anh, cỡ tối thiểu 14 px. Chưa có ảnh riêng: tờ phiếu và mặt bàn vẽ bằng Frame,
-- panel dùng chung ảnh mg_panel_lg.
--
-- Nối với server giống Count: InteractMinigame = "MG10" thì mở; xong thì chờ tới InteractEnd rồi Minigame.Report "Done".
-- Bản chơi thử không cần server: lệnh chat /papers (mở hoặc đóng), /papers hard (bản khó), /papers monster.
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

local Papers = {}

local KIND = "MG10"

-- Số luật. Khi nhóm thống nhất thì chuyển vào Config.Task.Minigame
local RULES = {
	SheetCount = 6, -- GDD: 6 tờ (node MG_SoTo ghi đè)
	MinValid = 2, -- trong xấp ít nhất bấy nhiêu tờ đủ chữ ký…
	MinInvalid = 2, -- …và bấy nhiêu tờ thiếu
	WrongLockSeconds = 0.5,
	NextDelay = 0.35, -- giây từ lúc tờ đi tới lúc tờ kế hiện
}

-- Âm (AudioDefs). Chưa có file thì Audio bỏ qua, game vẫn chạy
local SOUND = {
	Stamp = "Mot_DongDau",
	Slide = "Mot_LatGiay",
	Wrong = "Mot_BamSai",
}

-- Tên in trên phiếu (người nhận) và chữ ký (viết tắt)
local NAMES = {
	"Pvt. Nguyen Van An", "Pvt. Tran Duc Binh", "Pvt. Le Hoang Cuong", "Pvt. Pham Quoc Dat",
	"Pvt. Vo Minh Duc", "Pvt. Dang Thanh Hai", "Pvt. Bui Van Hung", "Pvt. Do Trong Khoa",
	"Pvt. Ho Tuan Kiet", "Pvt. Ngo Bao Long", "Pvt. Duong Van Nam", "Pvt. Ly Hoai Phong",
}
local SIGNERS = { "N.Thanh", "Tr.Son", "L.Vinh", "Ph.Quan", "D.Hoa", "V.Tung" }

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg dùng chung với Gauge, co giãn bằng 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	AnchorPoint = Vector2.new(0.5, 0.5),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, 0),
	MinScale = 0.5,
	Scale = 1.66, -- bằng Shelf, Count, Tune
	Size = Vector2.new(520, 360),
	Desk = { X = 16, Y = 40, W = 488, H = 266 }, -- mặt bàn
	Sheet = { X = 20, Y = 14, W = 280, H = 238 }, -- tờ phiếu, tính trong mặt bàn
	Buttons = { X = 318, Y = 70, W = 154, H = 46, Gap = 16 }, -- hai nút, tính trong mặt bàn
	DeskColor = Color3.fromRGB(62, 45, 32), -- mặt bàn gỗ
	PaperColor = Color3.fromRGB(236, 228, 206),
	InkColor = Color3.fromRGB(40, 36, 52),
	SignColor = Color3.fromRGB(30, 50, 120),
	StampColor = Color3.fromRGB(176, 38, 34),
	StampButton = Color3.fromRGB(58, 120, 72),
	AsideButton = Color3.fromRGB(96, 92, 86),
	DoneColor = Color3.fromRGB(63, 207, 90),
	TextColor = Color3.fromRGB(241, 241, 238),
	OkColor = Color3.fromRGB(157, 255, 180),
	AlertColor = Color3.fromRGB(255, 138, 122),
	Muted = 0.4,
	Font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	PaperFont = Font.new("rbxasset://fonts/families/SpecialElite.json"),
	SignFont = Font.new("rbxasset://fonts/families/PermanentMarker.json"),
	KeyFont = Enum.Font.GothamBold,
	TextSize = 14,
	FaintSign = 0.55, -- độ trong suốt chữ ký ở bản khó
	ToastSeconds = 1.6,
	SpotImage = "rbxassetid://135849721310256", -- timdung_spot 512×512 của Find (dùng chung với Count)
	SpotSize = 240, -- cỡ ảnh quầng sáng
	LightRadius = 92, -- bán kính quanh chuột chữ rõ hẳn (px)
	SheetLightRadius = 190, -- bán kính quanh chuột nền tờ phiếu sáng hẳn (px)
	DarkFloor = 0.82, -- độ sáng ngoài quầng đèn (0 = đen hẳn)
	Demo = true,
}

type Sheet = {
	name: string,
	number: number,
	issued: string, -- chữ ký ô 1; "" là thiếu, "." là chấm mực mồi (bản khó)
	received: string,
}
type Stack = { sheets: { Sheet }, index: number, hard: boolean }

local root: Frame
local scale: UIScale -- scale thật = fitScale × pop (xem Lockpick)
local fitScale: UIScale -- addScaled ghi vào đây; render không được ghi đè
local toast: TextLabel
local cardStroke: UIStroke
local doing: TextLabel
local desk: Frame
local sheetFrame: Frame
local sheetStroke: UIStroke
local nameLabel: TextLabel
local numberLabel: TextLabel
local signLabels: { TextLabel } = {}
local stampMark: TextLabel
local stampButton: TextButton
local asideButton: TextButton
local countLabel: TextLabel
local modalButton: TextButton
local spot: ImageLabel
local litTexts: { TextLabel } = {} -- chữ trên tờ phiếu, rõ hơn khi ở trong quầng đèn
local litLines: { Frame } = {}
local baseTransparency: { [TextLabel]: number } = {} -- độ trong suốt khi rọi thẳng (chữ ký mờ ở bản khó)
local pointer: Vector2? = nil

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local stack: Stack? = nil
local finishing = false
local lockedUntil = 0
local toastUntil = 0
local shakeUntil = 0
local shaking = false
local kept: { [string]: Stack } = {}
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

local function paperText(name: string, parent: Instance, size: number): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.FontFace = LOOK.PaperFont
	t.TextSize = math.max(size, 14)
	t.TextColor3 = LOOK.InkColor
	t.TextXAlignment = Enum.TextXAlignment.Left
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

local function nightNumber(): number
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	local n = nightState and nightState:GetAttribute("Night")
	return if typeof(n) == "number" then n else 1
end

local function readTask(node: Instance?)
	-- Tiêu đề tiếng Anh ghi ngay ở đây (Title trong TaskDefs có thể còn tiếng Việt); toà chỉ ghi mã
	local where = "issue log"
	local code = node and node:GetAttribute("Building")
	if typeof(code) == "string" then
		where = "Building " .. code .. " · issue log"
	end
	setDoing("Records check", where)
end

local function report(id: string, result: "Done" | "Fail")
	local minigame = controllers.Minigame
	if minigame and minigame.Report then
		minigame.Report(id, result)
	end
end

-- Xấp phiếu mới: số tờ đủ / thiếu chữ ký trộn ngẫu nhiên, mỗi loại ít nhất MinValid / MinInvalid tờ
local function newStack(count: number, hard: boolean): Stack
	count = math.max(count, RULES.MinValid + RULES.MinInvalid)
	local valid: { boolean } = {}
	for i = 1, count do
		valid[i] = if i <= RULES.MinValid then true elseif i <= RULES.MinValid + RULES.MinInvalid then false else rng:NextNumber() < 0.5
	end
	for i = count, 2, -1 do
		local j = rng:NextInteger(1, i)
		valid[i], valid[j] = valid[j], valid[i]
	end
	local sheets: { Sheet } = {}
	for i = 1, count do
		local issued = SIGNERS[rng:NextInteger(1, #SIGNERS)]
		local name = NAMES[rng:NextInteger(1, #NAMES)]
		local received = string.match(name, "(%S+)$") or "X"
		if not valid[i] then
			local missing = if hard and rng:NextNumber() < 0.6 then "." else ""
			if rng:NextNumber() < 0.5 then
				issued = missing
			else
				received = missing
			end
		end
		sheets[i] = { name = name, number = rng:NextInteger(100, 999), issued = issued, received = received }
	end
	return { sheets = sheets, index = 1, hard = hard }
end

local function isValid(sheet: Sheet): boolean
	local function signed(s: string): boolean
		return s ~= "" and s ~= "."
	end
	return signed(sheet.issued) and signed(sheet.received)
end

local function renderCount()
	local s = stack
	if s == nil then
		return
	end
	local done = math.min(s.index - 1, #s.sheets)
	countLabel.Text = string.format("%d/%d", done, #s.sheets)
	countLabel.TextColor3 = if done >= #s.sheets then LOOK.DoneColor else LOOK.TextColor
end

-- Đổ tờ hiện tại vào khung tờ phiếu
local function showSheet(slideIn: boolean)
	local s = stack
	if s == nil then
		return
	end
	local sheet = s.sheets[s.index]
	if sheet == nil then
		sheetFrame.Visible = false
		return
	end
	sheetFrame.Visible = true
	nameLabel.Text = "To: " .. sheet.name
	numberLabel.Text = string.format("No. %03d", sheet.number)
	for i, value in { sheet.issued, sheet.received } do
		local sign = signLabels[i]
		sign.Text = value
		sign.Rotation = rng:NextNumber(-6, 6)
		baseTransparency[sign] = if s.hard and value ~= "." then LOOK.FaintSign else 0
		sign.TextSize = if value == "." then 26 else 22
	end
	stampMark.Visible = false
	sheetStroke.Transparency = 1
	local p = LOOK.Sheet
	sheetFrame.Rotation = rng:NextNumber(-2, 2)
	if slideIn then
		sheetFrame.Position = UDim2.fromOffset(p.X + 60, p.Y)
		sheetFrame.BackgroundTransparency = 0.6
		tween(sheetFrame, 0.18, { Position = UDim2.fromOffset(p.X, p.Y), BackgroundTransparency = 0 })
	else
		sheetFrame.Position = UDim2.fromOffset(p.X, p.Y)
		sheetFrame.BackgroundTransparency = 0
	end
	renderCount()
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	modalButton.Modal = false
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
	local node = if isDemo then nil else nodeOf(id)
	local saved = kept[id]
	if saved then
		stack = saved
	else
		local hard = forceHard == true or nightNumber() >= 3 or (node ~= nil and node:GetAttribute("MG_KhoNhin") == true)
		stack = newStack(positiveInteger(node, "MG_SoTo") or RULES.SheetCount, hard)
	end
	if isDemo then
		setDoing("Records check", "Building 30 · issue log")
	else
		readTask(node)
	end
	showSheet(true)
	root.Visible = true
	scale.Scale = fitScale.Scale * 0.96
	Audio.Play2D("Mot_DenPin") -- bật đèn pin rọi sổ
	modalButton.Modal = true -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra để bấm nút
end

local function closeModal()
	modalButton.Modal = false
end

local function quit(now: number)
	if not open or finishing then
		return
	end
	if stack then
		kept[currentId] = stack
	end
	if not demo then
		report(currentId, "Fail")
	end
	closeModal()
	close("Exited · checked sheets kept", nil, now)
end

local function finish(now: number)
	finishing = true
	kept[currentId] = nil
	showToast("Issue log checked", LOOK.OkColor, now)
	local id = currentId
	if demo then
		task.delay(1, function()
			if open and currentId == id then
				closeModal()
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
			closeModal()
			close(nil, nil, os.clock())
		end
	end)
end

-- Người chơi chọn đóng dấu (stamp = true) hoặc gạt ra (stamp = false)
local function decide(stamp: boolean, now: number)
	local s = stack
	if not open or finishing or s == nil or now < lockedUntil then
		return
	end
	local sheet = s.sheets[s.index]
	if sheet == nil then
		return
	end
	if isValid(sheet) ~= stamp then
		-- sai: tờ ở lại (GDD), rung đỏ, khoá thao tác
		lockedUntil = now + RULES.WrongLockSeconds
		shakeUntil = now + 0.35
		sheetStroke.Color = LOOK.AlertColor
		sheetStroke.Transparency = 0
		tween(sheetStroke, 0.5, { Transparency = 1 }, 0.15, Enum.EasingStyle.Sine)
		Audio.Play2D(SOUND.Wrong)
		showToast(if stamp then "A signature is missing" else "Both signatures are there", LOOK.AlertColor, now)
		return
	end
	lockedUntil = now + RULES.NextDelay + 0.2
	local p = LOOK.Sheet
	if stamp then
		Audio.Play2D(SOUND.Stamp)
		stampMark.Visible = true
		stampMark.TextTransparency = 1
		tween(stampMark, 0.08, { TextTransparency = 0.05 })
		tween(sheetFrame, 0.22, { Position = UDim2.fromOffset(p.X, p.Y - 260) }, 0.2)
	else
		Audio.Play2D(SOUND.Slide)
		tween(sheetFrame, 0.22, { Position = UDim2.fromOffset(p.X - 280, p.Y + 30), Rotation = -14 })
	end
	s.index += 1
	renderCount()
	local id = currentId
	task.delay(RULES.NextDelay + 0.2, function()
		if not open or currentId ~= id or stack ~= s then
			return
		end
		if s.index > #s.sheets then
			finish(os.clock())
		else
			showSheet(true)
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
	if stack then
		kept[currentId] = stack
	end
	task.delay(1, function()
		closeModal()
		close("Interrupted · checked sheets kept", LOOK.AlertColor, os.clock())
	end)
end

local function actionButton(name: string, text: string, color: Color3, y: number): TextButton
	local b = LOOK.Buttons
	local button = Instance.new("TextButton")
	button.Name = name
	button.AutoButtonColor = true
	button.BackgroundColor3 = color
	button.Position = UDim2.fromOffset(b.X, y)
	button.Size = UDim2.fromOffset(b.W, b.H)
	button.FontFace = LOOK.Font
	button.TextSize = 18
	button.TextColor3 = LOOK.TextColor
	button.Text = text
	button.ZIndex = 3
	button.Parent = desk
	corner(button, 6)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Color3.new(0, 0, 0)
	stroke.Transparency = 0.5
	stroke.Parent = button
	return button
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Papers", look.Size, Vector2.zero, ctx.gui)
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

	-- Nút trong suốt phủ panel chỉ để Modal thả chuột (góc nhìn thứ nhất khoá chuột)
	modalButton = Instance.new("TextButton")
	modalButton.Name = "Modal"
	modalButton.Text = ""
	modalButton.BackgroundTransparency = 1
	modalButton.Size = UDim2.fromScale(1, 1)
	modalButton.ZIndex = 0
	modalButton.Parent = root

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

	-- Mặt bàn
	local d = look.Desk
	desk = plainFrame("Desk", Vector2.new(d.W, d.H), Vector2.new(d.X, d.Y), root)
	desk.BackgroundTransparency = 0
	desk.BackgroundColor3 = look.DeskColor
	desk.ClipsDescendants = true
	corner(desk, 8)

	-- Quầng sáng đèn pin (nằm dưới tờ phiếu, chỉ làm sáng mặt bàn)
	spot = Instance.new("ImageLabel")
	spot.Name = "Spot"
	spot.Image = look.SpotImage
	spot.BackgroundTransparency = 1
	spot.ScaleType = Enum.ScaleType.Stretch
	spot.AnchorPoint = Vector2.new(0.5, 0.5)
	spot.Size = UDim2.fromOffset(look.SpotSize, look.SpotSize)
	spot.Position = UDim2.fromOffset(d.W / 2, d.H / 2)
	spot.ImageTransparency = 0.5
	spot.Interactable = false
	spot.ZIndex = 1
	spot.Parent = desk

	-- Tờ phiếu
	local p = look.Sheet
	sheetFrame = plainFrame("Sheet", Vector2.new(p.W, p.H), Vector2.new(p.X, p.Y), desk)
	sheetFrame.BackgroundTransparency = 0
	sheetFrame.BackgroundColor3 = look.PaperColor
	sheetFrame.ZIndex = 2
	corner(sheetFrame, 3)
	sheetStroke = Instance.new("UIStroke")
	sheetStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	sheetStroke.Thickness = 3
	sheetStroke.Transparency = 1
	sheetStroke.Parent = sheetFrame

	local header = paperText("Header", sheetFrame, 16)
	header.Text = "SUPPLY ISSUE FORM"
	header.TextXAlignment = Enum.TextXAlignment.Center
	header.Position = UDim2.fromOffset(10, 10)
	header.Size = UDim2.fromOffset(p.W - 20, 20)
	header.ZIndex = 3
	numberLabel = paperText("Number", sheetFrame, 14)
	numberLabel.TextXAlignment = Enum.TextXAlignment.Right
	numberLabel.Position = UDim2.fromOffset(10, 34)
	numberLabel.Size = UDim2.fromOffset(p.W - 20, 18)
	numberLabel.ZIndex = 3
	nameLabel = paperText("Name", sheetFrame, 14)
	nameLabel.Position = UDim2.fromOffset(12, 58)
	nameLabel.Size = UDim2.fromOffset(p.W - 24, 18)
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	nameLabel.ZIndex = 3
	local item = paperText("Item", sheetFrame, 14)
	item.Text = "Item: uniform set x1"
	item.Position = UDim2.fromOffset(12, 80)
	item.Size = UDim2.fromOffset(p.W - 24, 18)
	item.TextTruncate = Enum.TextTruncate.AtEnd
	item.ZIndex = 3
	litTexts = { header, numberLabel, nameLabel, item }

	-- Hai ô ký
	for i, caption in { "Issued by", "Received by" } do
		local y = 112 + (i - 1) * 60
		local cap = paperText("Caption" .. i, sheetFrame, 14)
		cap.Text = caption
		cap.TextTransparency = 0.25
		cap.Position = UDim2.fromOffset(12, y)
		cap.Size = UDim2.fromOffset(110, 18)
		cap.ZIndex = 3
		table.insert(litTexts, cap)
		baseTransparency[cap] = 0.25
		local line = plainFrame("Line" .. i, Vector2.new(p.W - 24, 1), Vector2.new(12, y + 46), sheetFrame)
		line.BackgroundTransparency = 0.3
		line.BackgroundColor3 = look.InkColor
		line.ZIndex = 3
		table.insert(litLines, line)
		local sign = Instance.new("TextLabel")
		sign.Name = "Sign" .. i
		sign.BackgroundTransparency = 1
		sign.FontFace = look.SignFont
		sign.TextSize = 22
		sign.TextColor3 = look.SignColor
		sign.TextXAlignment = Enum.TextXAlignment.Left
		sign.Position = UDim2.fromOffset(40 + (i - 1) * 30, y + 16)
		sign.Size = UDim2.fromOffset(150, 30)
		sign.ZIndex = 4
		sign.Parent = sheetFrame
		signLabels[i] = sign
		table.insert(litTexts, sign)
	end

	-- Dấu đỏ (hiện khi đóng dấu đúng)
	stampMark = Instance.new("TextLabel")
	stampMark.Name = "Stamp"
	stampMark.BackgroundTransparency = 1
	stampMark.FontFace = look.PaperFont
	stampMark.TextSize = 34
	stampMark.TextColor3 = look.StampColor
	stampMark.Text = "APPROVED"
	stampMark.Rotation = -14
	stampMark.Position = UDim2.fromOffset(20, 120)
	stampMark.Size = UDim2.fromOffset(p.W - 40, 50)
	stampMark.ZIndex = 5
	stampMark.Visible = false
	stampMark.Parent = sheetFrame
	local stampBorder = Instance.new("UIStroke")
	stampBorder.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stampBorder.Color = look.StampColor
	stampBorder.Thickness = 3
	stampBorder.Parent = stampMark

	-- Hai nút
	local b = look.Buttons
	stampButton = actionButton("StampButton", "STAMP", look.StampButton, b.Y)
	asideButton = actionButton("AsideButton", "SET ASIDE", look.AsideButton, b.Y + b.H + b.Gap)
	local note = label("ButtonNote", desk, 14)
	note.Text = "2 signatures: stamp\nmissing one: set aside"
	note.TextTransparency = look.Muted
	note.Position = UDim2.fromOffset(b.X, b.Y + 2 * b.H + 2 * b.Gap)
	note.Size = UDim2.fromOffset(b.W, 40)
	note.TextWrapped = true
	note.ZIndex = 3

	-- Hàng dưới: hướng dẫn, số tờ
	local fy = d.Y + d.H + 12
	local hintText = label("HintText", root)
	hintText.Text = "Check both signatures on each slip"
	hintText.Position = UDim2.fromOffset(d.X + 4, fy)
	hintText.Size = UDim2.fromOffset(360, 26)
	countLabel = label("CountText", root, 16)
	countLabel.TextXAlignment = Enum.TextXAlignment.Right
	countLabel.Position = UDim2.fromOffset(look.Size.X - 24 - 60, fy)
	countLabel.Size = UDim2.fromOffset(60, 26)

	-- Thông báo ngắn ngay trên mép trên panel, sống cả khi panel đã đóng
	local toastOffset = Vector2.new(look.Offset.X, look.Offset.Y - look.Size.Y * look.AnchorPoint.Y - 8)
	local toastHolder = plainFrame("PapersToast", Vector2.new(look.Size.X, 28), Vector2.zero, ctx.gui)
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

-- Tâm một ô giao diện trong khung thiết kế của panel (theo vị trí đang vẽ, kể cả khi tờ đang trượt)
local function panelCenter(gui: GuiObject): Vector2
	local c = gui.AbsolutePosition + gui.AbsoluteSize / 2
	return (c - root.AbsolutePosition) / root.AbsoluteSize * LOOK.Size
end

-- Độ sáng 0..1 tại một điểm, mượt dần về mép vùng sáng
local function lightAt(at: Vector2?, point: Vector2, radius: number): number
	if at == nil then
		return 0
	end
	local k = math.clamp(1 - (point - at).Magnitude / radius, 0, 1)
	return k * k * (3 - 2 * k)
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

	-- rung tờ khi sai
	local p = LOOK.Sheet
	if now < shakeUntil then
		shaking = true
		sheetFrame.Position = UDim2.fromOffset(p.X + math.sin(now * 60) * 4, p.Y)
	elseif shaking then
		shaking = false
		sheetFrame.Position = UDim2.fromOffset(p.X, p.Y)
	end
	local blocked = now < lockedUntil or finishing
	stampButton.AutoButtonColor = not blocked
	asideButton.AutoButtonColor = not blocked
	stampButton.TextTransparency = if blocked then 0.5 else 0
	asideButton.TextTransparency = if blocked then 0.5 else 0

	-- Đèn pin: quầng sáng theo chuột làm tờ giấy và chữ quanh đó sáng thêm
	local d = LOOK.Desk
	local at = panelPoint()
	if at then
		spot.Position = UDim2.fromOffset(math.clamp(at.X - d.X, 0, d.W), math.clamp(at.Y - d.Y, 0, d.H))
	end
	spot.Visible = at ~= nil
	local floor = LOOK.DarkFloor
	local paper = lightAt(at, panelCenter(sheetFrame), LOOK.SheetLightRadius)
	sheetFrame.BackgroundColor3 = Color3.new(0, 0, 0):Lerp(LOOK.PaperColor, floor + (1 - floor) * paper)
	for _, t in litTexts do
		local light = lightAt(at, panelCenter(t), LOOK.LightRadius)
		local base = baseTransparency[t] or 0
		t.TextTransparency = 1 - (1 - base) * (floor + (1 - floor) * light)
	end
	for _, line in litLines do
		local light = lightAt(at, panelCenter(line), LOOK.LightRadius * 1.4)
		line.BackgroundTransparency = 1 - 0.7 * (floor + (1 - floor) * light)
	end
end

local function trackHumanoid(character: Model?)
	humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
end

local function onMinigameChanged()
	local now = os.clock()
	local kind = player:GetAttribute("InteractMinigame")
	local id = player:GetAttribute("InteractId")
	if kind == KIND and typeof(id) == "string" and id ~= "" then
		if open and currentId == id then
			return
		end
		closeModal()
		close(nil, nil, now)
		openGame(id, false)
	elseif open and not demo then
		if finishing then
			closeModal()
			close(nil, nil, now)
		else
			if stack then
				kept[currentId] = stack
			end
			closeModal()
			close("Interrupted · checked sheets kept", LOOK.AlertColor, now)
		end
	end
end

-- Toạ độ con trỏ cùng hệ với AbsolutePosition (trừ GuiInset như Count)
local function screenPosition(input: InputObject): Vector2
	if input.UserInputType == Enum.UserInputType.Touch then
		return Vector2.new(input.Position.X, input.Position.Y)
	end
	return UserInputService:GetMouseLocation() - GuiService:GetGuiInset()
end

function Papers.Build(ctx: Util.Context)
	build(ctx)
end

function Papers.Start(ctx: Util.Context)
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

	stampButton.Activated:Connect(function()
		decide(true, os.clock())
	end)
	asideButton.Activated:Connect(function()
		decide(false, os.clock())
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
		command.Name = "PapersDemoCommand"
		command.PrimaryAlias = "/papers"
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

function Papers.Render(dt: number, now: number)
	render(dt, now)
end

return Papers
