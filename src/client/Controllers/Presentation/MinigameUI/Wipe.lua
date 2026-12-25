--!strict
-- Controllers/Presentation/MinigameUI/Wipe (cụm K7 Trình bày, phía client)
-- Mini game Lau (MG3) · Xoá bảng trong task Dọn lớp. Mỗi bảng là một node, mỗi lần tương tác lau một bảng.
--   Panel giữa phía dưới màn hình: dải "Đang làm" + [Q] Thoát → mặt bảng → biểu tượng "Wipe the board", thanh tiến độ, %.
--   Nội dung bảng ghép ngẫu nhiên từ các mảnh phấn (Figma "Chalk Pieces") theo một trong vài bố cục, nên mỗi
--   lần chơi một khác. Cách xoá: mảnh phấn nằm dưới, phía trên phủ lưới ô cắt từ chính ảnh mặt bảng; lau tới
--   đâu ô ở đó đặc dần lên che phấn đi. Chỉ ô nằm đè lên mảnh phấn mới tạo và mới tính %.
--   Luật (bản web đã duyệt): giữ chuột trái rê qua lại; mỗi chỗ lau khoảng 2 lượt; đủ 85% là xong, phần sót tự mờ;
--   tốc độ xoá bị giới hạn để nhanh nhất cũng mất Config.Task.Minigame.MinSeconds.MG3 giây.
--   Thoát (Q hoặc di chuyển) gửi "Fail" và giữ nguyên bảng đang lau dở ở client cho lần sau.
--
-- Nối với server giống Twist: InteractMinigame = "MG3" thì mở; xong thì chờ tới InteractEnd rồi Minigame.Report "Done".
-- Bản chơi thử không cần server: lệnh chat /lau (mở hoặc đóng), /lau quai (giả lập quái tới gần).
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

local Wipe = {}

local KIND = "MG3"

-- Số luật (bản web đã duyệt). Khi nhóm thống nhất thì chuyển vào Config.Task.Minigame
local RULES = {
	Threshold = 0.85, -- xoá được bấy nhiêu phần thì xong (MG_XoaPhanTram)
	Passes = 2, -- số lượt lau qua một chỗ thì sạch
	FallbackMinSeconds = 3, -- khi Config chưa có MinSeconds.MG3
}

-- Mảnh phấn: Size là kích thước frame Figma (ảnh 2x). Code đặt mảnh vào ô của bố cục, co nhỏ nếu không vừa.
-- Group lấy từ tên: title, block, drawing, doodle. Context "la" chỉ xuất hiện từ Đêm 2 (hiện chưa có mảnh nào).
-- Thêm mảnh mới: thêm một dòng. Kích thước ước theo hướng dẫn vẽ; lệch với Figma thì sửa Size cho đúng.
-- Mảnh chỉ có chữ (Tiến 25/12, thay chín ảnh chữ tiếng Việt): Text viết bằng LOOK.ChalkFont cỡ TextSize; Size là
-- khung vừa khít chữ ở cỡ đó, đổi chữ thì đo lại bằng TextService. Có ảnh vẽ tay thì thay Text bằng Image.
type Piece = { Name: string, Image: string?, Text: string?, TextSize: number?, Size: Vector2 }
local PIECES: { Piece } = {
	{ Name = "chalk_title_01_truc", Text = "DUTY ROSTER - Week 12", TextSize = 60, Size = Vector2.new(402, 62) },
	{ Name = "chalk_title_02_hoc", Text = "Lesson 7: Quadratics", TextSize = 60, Size = Vector2.new(348, 62) },
	{ Name = "chalk_title_03_hoc", Text = "15-MINUTE QUIZ", TextSize = 60, Size = Vector2.new(287, 62) },
	{ Name = "chalk_title_04_any", Text = "NOTICE", TextSize = 60, Size = Vector2.new(133, 62) },
	{ Name = "chalk_block_01_truc", Text = "Mon: Huy     Tue: Lan     Wed: Duc\nThu: Nga     Fri: Quan\nBe on time!", TextSize = 42, Size = Vector2.new(376, 128) },
	{ Name = "chalk_block_02_hoc", Image = "rbxassetid://82936263558511", Size = Vector2.new(360, 150) },
	{ Name = "chalk_block_05_any", Text = "Clean-up today: Team 3\nWipe the board, fans off", TextSize = 46, Size = Vector2.new(305, 94) },
	{ Name = "chalk_block_07_hoc", Text = "Homework: ex. 2, 3, 4, 5", TextSize = 56, Size = Vector2.new(361, 58) },
	{ Name = "chalk_block_08_truc", Text = "Lock this room when you leave.\nNo lights in the hallway.", TextSize = 46, Size = Vector2.new(390, 94) },
	{ Name = "chalk_drawing_01_hoc", Image = "rbxassetid://89339233552374", Size = Vector2.new(250, 200) },
	{ Name = "chalk_drawing_03_hoc", Image = "rbxassetid://76715835887312", Size = Vector2.new(250, 90) },
	{ Name = "chalk_doddle_02_any", Text = "10/10", TextSize = 64, Size = Vector2.new(104, 66) },
	{ Name = "chalk_doddle_04_any", Image = "rbxassetid://129951469447339", Size = Vector2.new(80, 80) },
}

-- Bố cục: các ô (px thiết kế, tính từ góc trên trái của mặt bảng 452×160). Mỗi bảng: 1 tiêu đề, 1 khối, 1 hình, 1 vẽ bậy
type Slot = { Group: string, X: number, Y: number, W: number, H: number }
local LAYOUTS: { { Slot } } = {
	{
		{ Group = "title", X = 8, Y = 4, W = 300, H = 48 },
		{ Group = "block", X = 8, Y = 56, W = 280, H = 102 },
		{ Group = "drawing", X = 296, Y = 52, W = 152, H = 106 },
		{ Group = "doodle", X = 320, Y = 4, W = 128, H = 44 },
	},
	{
		{ Group = "drawing", X = 6, Y = 6, W = 160, H = 150 },
		{ Group = "title", X = 176, Y = 4, W = 272, H = 48 },
		{ Group = "block", X = 176, Y = 56, W = 272, H = 100 },
	},
	{
		{ Group = "title", X = 70, Y = 4, W = 300, H = 48 },
		{ Group = "block", X = 6, Y = 56, W = 270, H = 100 },
		{ Group = "drawing", X = 284, Y = 56, W = 164, H = 100 },
		{ Group = "doodle", X = 380, Y = 4, W = 68, H = 48 },
	},
}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg 1120×600 dùng chung với Vặn, co giãn bằng 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	BoardImage = "rbxassetid://97823852019888", -- lau_board 960×400
	EraserImage = "rbxassetid://124455674766971", -- lau_eraser 128×96
	DustImage = "rbxassetid://109605924217364", -- lau_dust 32×32 trắng
	HintImage = "rbxassetid://88954587579778", -- lau_hint_scrub 80×80 trắng
	-- Căng giữa màn hình, phóng to cả panel (bảng, chữ, cái lau) ×1,85 so với khung thiết kế
	AnchorPoint = Vector2.new(0.5, 0.5),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, 0),
	MinScale = 0.5,
	Scale = 1.85,
	Size = Vector2.new(520, 290),
	PieceMaxScale = 1.6, -- mảnh phấn được phóng to tới bấy nhiêu lần cỡ vẽ (ảnh 2x hiện ở ×0,8) để lấp kín ô
	Board = { X = 20, Y = 40, W = 480, H = 200 }, -- ảnh mặt bảng hiển thị
	Inner = { X = 14, Y = 12, W = 452, H = 160 }, -- mặt bảng trong khung gỗ, tính trong ảnh hiển thị
	Grid = Vector2.new(32, 12), -- số ô phủ
	Eraser = Vector2.new(64, 48),
	EraserTilt = -8,
	DustCount = 14,
	PieceTilt = 2, -- mảnh phấn xoay ngẫu nhiên ±độ
	BarWidth = 170,
	BarColor = Color3.fromRGB(255, 170, 40),
	DoneColor = Color3.fromRGB(63, 207, 90),
	TextColor = Color3.fromRGB(241, 241, 238),
	OkColor = Color3.fromRGB(157, 255, 180),
	AlertColor = Color3.fromRGB(255, 138, 122),
	Muted = 0.4,
	Font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	ChalkFont = Font.new("rbxasset://fonts/families/PatrickHand.json"), -- mảnh phấn chỉ có chữ
	ChalkColor = Color3.fromRGB(238, 236, 224),
	ChalkTransparency = 0.1,
	KeyFont = Enum.Font.GothamBold,
	TextSize = 14,
	ToastSeconds = 1.6,
	Demo = true,
}

type Placed = { piece: Piece, x: number, y: number, w: number, h: number, rot: number }
type Cell = { x: number, y: number, chalk: number, cover: ImageLabel? }
type BoardState = { placed: { Placed }, cells: { Cell } }

local root: Frame
local scale: UIScale -- scale thật = fitScale × pop (xem Lockpick)
local fitScale: UIScale -- addScaled ghi vào đây; render không được ghi đè
local toast: TextLabel
local cardStroke: UIStroke
local doing: TextLabel
local board: TextButton
local pieceLayer: Frame
local coverLayer: Frame
local sweep: Frame
local eraser: ImageLabel
local eraserScale: UIScale
local barFill: Frame
local pct: TextLabel
local dusts: { ImageLabel } = {}
local dustNext = 1

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local state: BoardState? = nil
local saved: { [string]: BoardState } = {} -- bảng lau dở theo InteractId
local dragging = false
local pointer: Vector2? = nil
local last: Vector2? = nil
local budget = 0
local finishing = false
local toastUntil = 0
local boardDone, boardMax = 0, 0
local demoBoard = 0
local humanoid: Humanoid? = nil
local controllers: { [string]: any } = {}
local rng = Random.new()
local cellSize = Vector2.new(LOOK.Inner.W / LOOK.Grid.X, LOOK.Inner.H / LOOK.Grid.Y)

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

local function minSeconds(): number
	local value = (Config.Task.Minigame.MinSeconds :: any)[KIND]
	return if typeof(value) == "number" then value else RULES.FallbackMinSeconds
end

-- Nhóm và ngữ cảnh lấy từ tên: chalk_<nhóm>_<số>_<ngữ cảnh>; "doddle" coi như "doodle"
local function groupOf(piece: Piece): (string, string)
	local group, context = string.match(piece.Name, "^chalk_(%a+)_%d+_(%a+)")
	group = if group == "doddle" then "doodle" else group
	return group or "", context or "any"
end

-- Ghép một bảng mới: chọn bố cục, mỗi ô bốc một mảnh đúng nhóm (không lặp), co cho vừa ô
local function makeBoard(night: number): BoardState
	local layout = LAYOUTS[rng:NextInteger(1, #LAYOUTS)]
	local used: { [Piece]: boolean } = {}
	local placed: { Placed } = {}
	for _, slot in layout do
		local best: { { piece: Piece, fit: number } } = {}
		local fallback: Piece? = nil
		local fallbackFit = 0
		for _, piece in PIECES do
			local group, context = groupOf(piece)
			if group == slot.Group and not used[piece] and (context ~= "la" or night >= 2) then
				-- phóng mảnh cho kín ô (giữ tỉ lệ), tối đa PieceMaxScale; mảnh phải co dưới 0,75 thì là không vừa
				local w, h = piece.Size.X / 2, piece.Size.Y / 2
				local fit = math.min(LOOK.PieceMaxScale, slot.W / w, slot.H / h)
				if fit >= 0.75 then
					table.insert(best, { piece = piece, fit = fit })
				elseif fit > fallbackFit then
					fallback, fallbackFit = piece, fit
				end
			end
		end
		local choice: Piece? = nil
		local fit = 0
		if #best > 0 then
			local pick = best[rng:NextInteger(1, #best)]
			choice, fit = pick.piece, pick.fit
		elseif fallback then
			choice, fit = fallback, fallbackFit
		end
		if choice then
			used[choice] = true
			local w, h = choice.Size.X / 2 * fit, choice.Size.Y / 2 * fit
			table.insert(placed, {
				piece = choice,
				x = slot.X + rng:NextNumber() * (slot.W - w),
				y = slot.Y + rng:NextNumber() * (slot.H - h),
				w = w,
				h = h,
				rot = rng:NextNumber(-LOOK.PieceTilt, LOOK.PieceTilt),
			})
		end
	end
	-- Ô có phấn: nằm đè lên khung của ít nhất một mảnh (thu vào 2 px để bớt ô trống ở mép)
	local cells: { Cell } = {}
	for row = 0, LOOK.Grid.Y - 1 do
		for col = 0, LOOK.Grid.X - 1 do
			local x, y = col * cellSize.X, row * cellSize.Y
			for _, p in placed do
				if x + cellSize.X > p.x + 2 and x < p.x + p.w - 2 and y + cellSize.Y > p.y + 2 and y < p.y + p.h - 2 then
					table.insert(cells, { x = x, y = y, chalk = 1, cover = nil })
					break
				end
			end
		end
	end
	return { placed = placed, cells = cells }
end

local function progress(): number
	local s = state
	if s == nil or #s.cells == 0 then
		return 0
	end
	local sum = 0
	for _, c in s.cells do
		sum += c.chalk
	end
	return 1 - sum / #s.cells
end

local function renderBar()
	local p = if finishing then 1 else progress()
	barFill.Size = UDim2.fromScale(math.min(1, p), 1)
	barFill.BackgroundColor3 = if p >= RULES.Threshold then LOOK.DoneColor else LOOK.BarColor
	pct.Text = string.format("%d%%", math.floor(p * 100))
end

-- Dựng lại mảnh phấn và lưới phủ của bảng hiện tại
local function showBoard(s: BoardState)
	pieceLayer:ClearAllChildren()
	coverLayer:ClearAllChildren()
	for i, p in s.placed do
		local piece: GuiObject
		if p.piece.Text then
			local chalk = Instance.new("TextLabel")
			chalk.Name = "Piece" .. i
			chalk.BackgroundTransparency = 1
			chalk.Size = UDim2.fromOffset(p.w, p.h)
			chalk.FontFace = LOOK.ChalkFont
			chalk.Text = p.piece.Text
			chalk.TextSize = (p.piece.TextSize or LOOK.TextSize) * p.w / p.piece.Size.X
			chalk.TextColor3 = LOOK.ChalkColor
			chalk.TextTransparency = LOOK.ChalkTransparency
			chalk.TextXAlignment = Enum.TextXAlignment.Left
			chalk.Parent = pieceLayer
			piece = chalk
		else
			piece = image("Piece" .. i, p.piece.Image or "", pieceLayer, Vector2.new(p.w, p.h))
		end
		piece.Position = UDim2.fromOffset(p.x, p.y)
		piece.Rotation = p.rot
	end
	-- Ô phủ hiện đúng phần mặt bảng ở chỗ đó (ảnh bảng 2x: toạ độ ảnh = toạ độ hiển thị × 2)
	local inner = LOOK.Inner
	for _, c in s.cells do
		local cover = Instance.new("ImageLabel")
		cover.BackgroundTransparency = 1
		cover.Image = LOOK.BoardImage
		cover.ImageRectOffset = Vector2.new((inner.X + c.x) * 2, (inner.Y + c.y) * 2)
		cover.ImageRectSize = cellSize * 2
		cover.Position = UDim2.fromOffset(c.x, c.y)
		cover.Size = UDim2.fromOffset(cellSize.X + 0.5, cellSize.Y + 0.5) -- chồng nửa px để không lộ đường kẻ
		cover.ImageTransparency = c.chalk
		cover.Parent = coverLayer
		c.cover = cover
	end
end

-- Tìm node đang tương tác và dòng task của nó để biết tên toà và số bảng đã xoá
local function readTask(id: string)
	boardDone, boardMax = 0, 0
	local title, where = "Tidy the classroom", ""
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
		local count, countMax = row:GetAttribute("Count"), row:GetAttribute("CountMax")
		if typeof(count) == "number" and typeof(countMax) == "number" then
			boardDone, boardMax = count, countMax
		end
	end
	if boardMax > 0 then
		where = string.format("%s — board %d/%d", if where ~= "" then where else "Classroom", math.min(boardDone + 1, boardMax), boardMax)
	end
	setDoing(title, if where ~= "" then where else "wipe the board")
end

local function nightNumber(): number
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	local n = nightState and nightState:GetAttribute("Night")
	return if typeof(n) == "number" then n else 1
end

local function report(id: string, result: string)
	local minigame = controllers.Minigame
	if minigame and minigame.Report then
		minigame.Report(id, result)
	end
end

local function setCursor(free: boolean)
	board.Modal = free -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra để lau
	UserInputService.MouseIconEnabled = true
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	dragging = false
	setCursor(false)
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
	last = nil
	budget = 0
	local s = saved[id] or makeBoard(nightNumber())
	saved[id] = s
	state = s
	showBoard(s)
	if isDemo then
		boardDone, boardMax = demoBoard, 2
		setDoing("Tidy the classroom", string.format("Classroom — board %d/2", demoBoard + 1))
	else
		readTask(id)
	end
	sweep.Visible = false
	renderBar()
	root.Visible = true
	scale.Scale = fitScale.Scale * 0.96
	setCursor(true)
end

local function quit(now: number)
	if not open or finishing then
		return
	end
	if not demo then
		report(currentId, "Fail")
	end
	close("Left · progress kept", nil, now)
end

local function finish(now: number)
	finishing = true
	dragging = false
	saved[currentId] = nil
	local s = state
	if s then
		for _, c in s.cells do
			c.chalk = 0
			if c.cover then
				tween(c.cover, 0.4, { ImageTransparency = 0 })
			end
		end
	end
	renderBar()
	-- vệt sáng quét ngang mặt bảng
	sweep.Position = UDim2.new(-0.3, 0, 0, 0)
	sweep.Visible = true
	tween(sweep, 0.6, { Position = UDim2.new(1, 0, 0, 0) }, 0.35, Enum.EasingStyle.Sine)
	local doneNow = boardDone + 1
	if boardMax > 0 then
		showToast(string.format("Board %d/%d wiped", math.min(doneNow, boardMax), boardMax), LOOK.OkColor, now)
	else
		showToast("Board wiped", LOOK.OkColor, now)
	end
	if demo then
		demoBoard = (demoBoard + 1) % 2
		task.delay(1.2, function()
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
	showToast("Something is coming…", LOOK.AlertColor, now)
	task.delay(1, function()
		close("Interrupted · progress kept", LOOK.AlertColor, os.clock())
	end)
end

local function spawnDust(at: Vector2, push: number)
	local d = dusts[dustNext]
	dustNext = dustNext % #dusts + 1
	local size = rng:NextNumber(6, 14)
	d.Size = UDim2.fromOffset(size, size)
	d.Position = UDim2.fromOffset(at.X + rng:NextNumber(-24, 24), at.Y + 10)
	d.ImageTransparency = 0.55
	d.Visible = true
	tween(d, rng:NextNumber(0.6, 1.1), {
		Position = UDim2.fromOffset(at.X + rng:NextNumber(-20, 20) - push * 0.3, at.Y - rng:NextNumber(8, 26)),
		ImageTransparency = 1,
	}, 0, Enum.EasingStyle.Quad)
end

-- Toạ độ con trỏ trong mặt bảng (px hiển thị, gốc ở góc trên trái của Inner), kẹp trong mặt bảng;
-- kèm cờ con trỏ có đang nằm trên ảnh bảng không
local function boardPoint(): (Vector2?, boolean)
	local p = pointer
	if p == nil then
		return nil, false
	end
	local size = board.AbsoluteSize
	if size.X <= 0 then
		return nil, false
	end
	local rel = (p - board.AbsolutePosition) / size * Vector2.new(LOOK.Board.W, LOOK.Board.H)
	local inside = rel.X >= 0 and rel.Y >= 0 and rel.X <= LOOK.Board.W and rel.Y <= LOOK.Board.H
	local inner = LOOK.Inner
	local hw, hh = LOOK.Eraser.X / 2, LOOK.Eraser.Y / 2
	return Vector2.new(
		math.clamp(rel.X - inner.X, hw * 0.4, inner.W - hw * 0.4),
		math.clamp(rel.Y - inner.Y, hh * 0.4, inner.H - hh * 0.4)
	), inside
end

local function scrub(dt: number, at: Vector2, now: number)
	local s = state
	if s == nil then
		return
	end
	local rate = #s.cells * RULES.Threshold / minSeconds()
	budget = math.min(budget + rate * dt, rate * 0.12)
	local from = last or at
	last = at
	local delta = at - from
	local dist = delta.Magnitude
	if dist < 0.5 then
		return
	end
	local ew, eh = LOOK.Eraser.X, LOOK.Eraser.Y
	-- một lượt đi qua một ô ≈ (cỡ lau + cỡ ô) quãng đường → xoá 1/Passes
	local k = 1 / (RULES.Passes * ((ew + eh) / 2 + (cellSize.X + cellSize.Y) / 2))
	local steps = math.ceil(dist / 4)
	local want: { [Cell]: number } = {}
	local total = 0
	for i = 1, steps do
		local px, py = from.X + delta.X * i / steps, from.Y + delta.Y * i / steps
		for _, c in s.cells do
			if c.chalk > 0 and c.x + cellSize.X >= px - ew / 2 and c.x <= px + ew / 2
				and c.y + cellSize.Y >= py - eh / 2 and c.y <= py + eh * 0.3 then
				local amount = (dist / steps) * k
				want[c] = (want[c] or 0) + amount
				total += amount
			end
		end
	end
	local factor = if total > budget then budget / total else 1
	local erased = 0
	for c, amount in want do
		local a = math.min(c.chalk, amount * factor)
		c.chalk -= a
		erased += a
		if c.cover then
			c.cover.ImageTransparency = c.chalk
		end
	end
	budget -= erased
	if erased > 0 then
		local inner = LOOK.Inner
		local count = math.min(3, math.floor(erased * 2.5) + (if rng:NextNumber() < 0.5 then 1 else 0))
		for _ = 1, count do
			spawnDust(Vector2.new(inner.X + at.X, inner.Y + at.Y), delta.X)
		end
	end
	renderBar()
	if progress() >= RULES.Threshold then
		finish(now)
	end
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Wipe", look.Size, Vector2.zero, ctx.gui)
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

	-- Mặt bảng là nút để bắt chuột; bên trong: mảnh phấn → lưới phủ → bụi → cái lau
	local b = look.Board
	board = Instance.new("TextButton")
	board.Name = "Board"
	board.Text = ""
	board.AutoButtonColor = false
	board.BackgroundTransparency = 1
	board.Position = UDim2.fromOffset(b.X, b.Y)
	board.Size = UDim2.fromOffset(b.W, b.H)
	board.Parent = root
	local boardImage = image("Image", look.BoardImage, board, Vector2.new(b.W, b.H))
	boardImage.ScaleType = Enum.ScaleType.Stretch

	local inner = look.Inner
	local innerFrame = plainFrame("Inner", Vector2.new(inner.W, inner.H), Vector2.new(inner.X, inner.Y), board)
	innerFrame.ClipsDescendants = true
	innerFrame.ZIndex = 2
	pieceLayer = plainFrame("Pieces", Vector2.new(inner.W, inner.H), Vector2.zero, innerFrame)
	coverLayer = plainFrame("Covers", Vector2.new(inner.W, inner.H), Vector2.zero, innerFrame)
	coverLayer.ZIndex = 2
	sweep = plainFrame("Sweep", Vector2.new(inner.W * 0.3, inner.H), Vector2.zero, innerFrame)
	sweep.BackgroundTransparency = 0
	sweep.BackgroundColor3 = Color3.new(1, 1, 1)
	sweep.ZIndex = 3
	sweep.Visible = false
	local sweepShade = Instance.new("UIGradient")
	sweepShade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.8),
		NumberSequenceKeypoint.new(1, 1),
	})
	sweepShade.Parent = sweep

	for i = 1, look.DustCount do
		local d = image("Dust" .. i, look.DustImage, board, Vector2.new(10, 10))
		d.AnchorPoint = Vector2.new(0.5, 0.5)
		d.ImageColor3 = Color3.fromRGB(240, 238, 228)
		d.Visible = false
		d.ZIndex = 4
		dusts[i] = d
	end
	eraser = image("Eraser", look.EraserImage, board, look.Eraser)
	eraser.AnchorPoint = Vector2.new(0.5, 0.5)
	eraser.Rotation = look.EraserTilt
	eraser.ZIndex = 5
	eraser.Visible = false
	eraserScale = Instance.new("UIScale")
	eraserScale.Parent = eraser

	-- Hàng dưới: biểu tượng lau + "Wipe the board", thanh tiến độ có vạch mốc, %
	local fy = b.Y + b.H + 12
	local hint = image("Hint", look.HintImage, root, Vector2.new(28, 28))
	hint.Position = UDim2.fromOffset(b.X, fy)
	local hintText = label("HintText", root)
	hintText.Text = "Wipe the board"
	hintText.Position = UDim2.fromOffset(b.X + 36, fy)
	hintText.Size = UDim2.fromOffset(120, 28)
	local bar = plainFrame("Bar", Vector2.new(look.BarWidth, 8), Vector2.new(b.X + b.W - look.BarWidth - 52, fy + 10), root)
	bar.BackgroundTransparency = 0.88
	bar.BackgroundColor3 = Color3.new(1, 1, 1)
	corner(bar, 4)
	barFill = plainFrame("Fill", Vector2.new(0, 8), Vector2.zero, bar)
	barFill.BackgroundTransparency = 0
	barFill.BackgroundColor3 = look.BarColor
	corner(barFill, 4)
	local mark = plainFrame("Mark", Vector2.new(2, 14), Vector2.new(look.BarWidth * RULES.Threshold - 1, -3), bar)
	mark.BackgroundTransparency = 0
	mark.BackgroundColor3 = Color3.new(1, 1, 1)
	mark.ZIndex = 2
	pct = label("Percent", root)
	pct.TextXAlignment = Enum.TextXAlignment.Right
	pct.Position = UDim2.fromOffset(b.X + b.W - 46, fy)
	pct.Size = UDim2.fromOffset(46, 28)

	-- Thông báo ngắn ngay trên panel, sống cả khi panel đã đóng
	local toastOffset = Vector2.new(look.Offset.X, look.Offset.Y - look.Size.Y * look.AnchorPoint.Y - 8) -- ngay trên mép trên panel
	local toastHolder = plainFrame("WipeToast", Vector2.new(look.Size.X, 28), Vector2.zero, ctx.gui)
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

	-- Cái lau đi theo con trỏ, kẹp trong mặt bảng
	local at, inside = boardPoint()
	eraser.Visible = at ~= nil and (inside or dragging)
	UserInputService.MouseIconEnabled = not eraser.Visible -- trên bảng thì con trỏ là cái lau
	if at then
		local inner = LOOK.Inner
		eraser.Position = UDim2.fromOffset(inner.X + at.X, inner.Y + at.Y)
		eraserScale.Scale = Util.approach(eraserScale.Scale, if dragging then 0.94 else 1, 20, dt)
		if dragging and not finishing then
			scrub(dt, at, now)
		else
			last = nil
		end
	end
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
			close("Interrupted · progress kept", LOOK.AlertColor, now)
		end
	end
end

function Wipe.Build(ctx: Util.Context)
	build(ctx)
end

function Wipe.Start(ctx: Util.Context)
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

	board.InputBegan:Connect(function(inputObject: InputObject)
		if not open or finishing or not isPointer(inputObject) then
			return
		end
		pointer = screenPosition(inputObject)
		dragging = true
		last = nil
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
		command.Name = "WipeDemoCommand"
		command.PrimaryAlias = "/lau"
		command.Triggered:Connect(function(_source: TextSource, text: string)
			local arg = string.lower(string.match(text, "^%S+%s+(%S+)") or "")
			local now = os.clock()
			if arg == "quai" then
				monsterNear(now)
			elseif open then
				quit(now)
			else
				openGame("demo" .. demoBoard, true)
			end
		end)
		command.Parent = TextChatService
	end
end

function Wipe.Render(dt: number, now: number)
	render(dt, now)
end

return Wipe
