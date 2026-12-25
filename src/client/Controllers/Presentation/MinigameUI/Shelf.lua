--!strict
-- Controllers/Presentation/MinigameUI/Shelf (cụm K7 Trình bày, phía client)
-- Mini game Xếp (MG7) · Xếp hồ sơ lên kệ (bước cuối của task Cất hồ sơ).
--   Panel căng giữa màn hình: dải "Đang làm" + [Q] Thoát → kệ sắt 2 tầng × 5 ngăn, mép mỗi ngăn dán nhãn năm
--   tăng dần; vài ngăn có sẵn hồ sơ cũ → thùng carton phía dưới có các bìa mang về → hàng dưới: biểu tượng kéo +
--   "Xếp đúng năm", chấm số bìa đã xếp.
--   Luật (bản web đã duyệt): kéo bìa thả vào ngăn có nhãn trùng năm (hoặc bấm bìa rồi bấm ngăn). Đúng thì bìa vào
--   ngăn, bụi bay; sai thì nhãn rung đỏ, bìa về thùng, khoá 0,4 giây. Xếp đủ là xong.
--   Thoát (Q hoặc di chuyển) gửi "Fail"; kệ và bìa đã xếp giữ ở client cho lần sau.
--
-- ẢNH CHƯA CÓ: kệ, thùng, bìa, nhãn đang vẽ tạm bằng Frame. Khi có asset Figma (mg7_shelf, mg7_folder,
-- mg7_spine_label, mg7_shelf_label, mg7_crate) thì điền ID vào LOOK, code tự dùng ảnh thay cho khung tạm.
-- Nối với server giống Twist: InteractMinigame = "MG7" thì mở; xong thì chờ tới InteractEnd rồi Minigame.Report "Done".
-- Chữ hiện cho người chơi bằng tiếng Anh, cỡ tối thiểu 14 px (Nam 14/12; tiêu đề không lấy Title tiếng Việt của TaskDefs).
-- Bản chơi thử không cần server: lệnh chat /xep (mở hoặc đóng), /xep quai (giả lập quái tới gần), /xep moi (kệ mới).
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

local Shelf = {}

local KIND = "MG7"

-- Số luật (bản web đã duyệt). Khi nhóm thống nhất thì chuyển vào Config.Task.Minigame
local RULES = {
	Slots = 10, -- 2 tầng × 5 ngăn
	Folders = 6, -- số bìa phải xếp
	WrongLockSeconds = 0.4,
	DragThreshold = 6,
	FirstYear = { 2010, 2015 }, -- năm của ngăn đầu tiên, bốc ngẫu nhiên
}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg 1120×600 dùng chung, co giãn bằng 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	ShelfImage = "", -- mg7_shelf 880×480 (chưa có: vẽ tạm bằng Frame)
	FolderImage = "", -- mg7_folder 72×176 trắng, code tô màu (chưa có)
	SpineLabelImage = "", -- mg7_spine_label 56×40 (chưa có)
	ShelfLabelImage = "", -- mg7_shelf_label 96×32 (chưa có)
	CrateImage = "", -- mg7_crate 880×120 (chưa có)
	DustImage = "rbxassetid://109605924217364", -- lau_dust dùng lại
	HintImage = "rbxassetid://130231721641474", -- timdung_hint_drag dùng lại
	AnchorPoint = Vector2.new(0.5, 0.5),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, -40), -- (0 → -40, Thành 02/12) nhích lên như Treo chìa để mép dưới không đè hàng ô vật phẩm
	MinScale = 0.5,
	Scale = 1.66, -- (1.4 → 1.66, Thành 02/12) panel cao ~740 px trên khung 1920×1080, ngang Treo chìa (344 × 2.15)
	Size = Vector2.new(470, 446),
	Stage = { X = 15, Y = 40, W = 440, H = 362 }, -- kệ ở trên (0–240), thùng ở dưới
	-- Kệ (px trong khu chơi, = px Figma ÷ 2): tâm 5 ngăn, mỗi tầng: đỉnh lòng ngăn, mặt ván, chỗ dán nhãn
	Centers = { 60, 140, 220, 300, 380 },
	Tiers = { { Top = 16, Floor = 112, Tag = 113 }, { Top = 124, Floor = 220, Tag = 221 } },
	SlotWidth = 80,
	Folder = Vector2.new(36, 88),
	SpineLabel = { X = 0, Y = 11, W = 36, H = 20 }, -- (28 → 36 rộng: năm 4 số cỡ 14 px)
	ShelfLabel = Vector2.new(48, 18), -- (16 → 18 cao: chữ 14 px)
	Crate = { Y = 300, H = 60 },
	CrateFloor = 330, -- chân bìa trong thùng
	CrateSpacing = 64,
	FolderColors = {
		Color3.fromRGB(47, 109, 179),
		Color3.fromRGB(192, 57, 43),
		Color3.fromRGB(46, 139, 87),
		Color3.fromRGB(212, 160, 23),
		Color3.fromRGB(125, 60, 152),
		Color3.fromRGB(22, 160, 133),
		Color3.fromRGB(211, 84, 0),
		Color3.fromRGB(52, 73, 94),
	},
	OldColor = Color3.fromRGB(110, 110, 104), -- hồ sơ cũ có sẵn trên kệ
	SteelColor = Color3.fromRGB(94, 106, 98),
	SteelDark = Color3.fromRGB(42, 46, 43),
	PaperColor = Color3.fromRGB(236, 230, 212),
	CardboardColor = Color3.fromRGB(180, 138, 90),
	InkColor = Color3.fromRGB(43, 43, 43),
	HotColor = Color3.fromRGB(255, 170, 40),
	DoneColor = Color3.fromRGB(63, 207, 90),
	WrongColor = Color3.fromRGB(255, 74, 58),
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

type FolderData = { label: string, color: Color3, slot: number? } -- slot: ngăn đã xếp vào
type SlotData = { label: string, filled: boolean }
type Round = { slots: { SlotData }, folders: { FolderData } }
type FolderView = { button: TextButton, text: TextLabel, home: Vector2, data: FolderData? }
type SlotView = { button: TextButton, tag: GuiObject, stroke: UIStroke, old: Frame }

local root: Frame
local scale: UIScale -- scale thật = fitScale × pop (xem Lockpick)
local fitScale: UIScale -- addScaled ghi vào đây; render không được ghi đè
local toast: TextLabel
local cardStroke: UIStroke
local doing: TextLabel
local stage: Frame
local slotViews: { SlotView } = {}
local folderViews: { FolderView } = {}
local dots: { Frame } = {}
local dusts: { ImageLabel } = {}
local dustNext = 1

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local round: Round? = nil
local saved: { [string]: Round } = {}
local selected: number? = nil
local dragging: number? = nil
local dragStart: Vector2? = nil
local dragOffset = Vector2.zero
local pointer: Vector2? = nil
local lockUntil = 0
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

-- Khung màu đặc (vẽ tạm khi chưa có ảnh)
local function block(name: string, parent: Instance, x: number, y: number, w: number, h: number, color: Color3, z: number?): Frame
	local f = plainFrame(name, Vector2.new(w, h), Vector2.new(x, y), parent)
	f.BackgroundTransparency = 0
	f.BackgroundColor3 = color
	f.ZIndex = z or 1
	f.Interactable = false
	return f
end

-- Chữ in trên nhãn giấy
local function inkText(parent: Instance, size: number?): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = "Text"
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.FontFace = LOOK.Font
	t.TextSize = math.max(size or 14, 14)
	t.TextColor3 = LOOK.InkColor
	t.ZIndex = 2
	t.Parent = parent
	return t
end

local function showToast(text: string, color: Color3?, now: number)
	toast.Text = text
	toast.TextColor3 = color or LOOK.TextColor
	toastUntil = now + LOOK.ToastSeconds
end

local function setDoing(title: string, where: string)
	doing.Text = string.format('<b>%s</b><font transparency="%.2f"> · %s</font>', title, LOOK.Muted, where)
end

local function slotPos(i: number): (number, number, number, number)
	local cols = #LOOK.Centers
	local tier = LOOK.Tiers[math.floor((i - 1) / cols) + 1]
	return LOOK.Centers[(i - 1) % cols + 1], tier.Top, tier.Floor, tier.Tag
end

-- Vị trí bìa: trong ngăn i, hoặc chỗ thứ k trong thùng (góc trên trái, px khu chơi)
local function slotFolderPos(i: number): Vector2
	local cx, _, floor = slotPos(i)
	return Vector2.new(cx - LOOK.Folder.X / 2, floor - LOOK.Folder.Y)
end

local function crateHome(k: number, n: number): Vector2
	local x = LOOK.Stage.W / 2 - (n - 1) * LOOK.CrateSpacing / 2 + (k - 1) * LOOK.CrateSpacing - LOOK.Folder.X / 2
	return Vector2.new(x, LOOK.CrateFloor - LOOK.Folder.Y)
end

local function makeRound(): Round
	local first = rng:NextInteger(RULES.FirstYear[1], RULES.FirstYear[2])
	local slots: { SlotData } = {}
	for i = 1, RULES.Slots do
		slots[i] = { label = tostring(first + i - 1), filled = true }
	end
	-- chọn ngăn trống cho các bìa mang về
	local empty: { number } = {}
	while #empty < RULES.Folders do
		local i = rng:NextInteger(1, RULES.Slots)
		if slots[i].filled then
			slots[i].filled = false
			table.insert(empty, i)
		end
	end
	-- bìa trong thùng xáo thứ tự
	for i = #empty, 2, -1 do
		local j = rng:NextInteger(1, i)
		empty[i], empty[j] = empty[j], empty[i]
	end
	local folders: { FolderData } = {}
	for k, i in empty do
		folders[k] = { label = slots[i].label, color = LOOK.FolderColors[(k - 1) % #LOOK.FolderColors + 1], slot = nil }
	end
	return { slots = slots, folders = folders }
end

local function placedCount(): number
	local r = round
	local n = 0
	if r then
		for _, f in r.folders do
			if f.slot then
				n += 1
			end
		end
	end
	return n
end

local function renderRound(animate: boolean)
	local r = round
	if r == nil then
		return
	end
	for i, view in slotViews do
		local s = r.slots[i]
		local text = view.tag:FindFirstChild("Text") :: TextLabel
		text.Text = s.label
		local oldText = view.old:FindFirstChild("Text", true) :: TextLabel
		oldText.Text = s.label
		-- hồ sơ cũ: ngăn đầy mà không phải do người chơi xếp
		local byPlayer = false
		for _, f in r.folders do
			if f.slot == i then
				byPlayer = true
			end
		end
		view.old.Visible = s.filled and not byPlayer
	end
	for k, view in folderViews do
		local f = r.folders[k]
		view.data = f
		view.button.Visible = f ~= nil
		if f then
			view.home = crateHome(k, #r.folders)
			view.text.Text = f.label
			view.button.BackgroundColor3 = f.color
			local tint = view.button:FindFirstChild("Image") :: ImageLabel?
			if tint then
				tint.ImageColor3 = f.color
			end
			local at = if f.slot then slotFolderPos(f.slot) else view.home
			if dragging ~= k then
				if animate then
					tween(view.button, 0.22, { Position = UDim2.fromOffset(at.X, at.Y) })
				else
					view.button.Position = UDim2.fromOffset(at.X, at.Y)
				end
			end
			view.button.ZIndex = if dragging == k then 12 elseif f.slot then 4 else 6
			local stroke = view.button:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Transparency = if selected == k then 0 else 1
			end
		end
	end
	local n = placedCount()
	for i, dot in dots do
		dot.Visible = i <= #r.folders
		dot.BackgroundTransparency = if i <= n then 0 else 1
	end
end

local function readTask(id: string)
	-- Tiêu đề tiếng Anh theo mẫu task (Title trong TaskDefs còn tiếng Việt); toà chỉ ghi mã
	local titles: { [string]: string } = { CatHoSo = "File records", KiemKe = "Warehouse count" }
	local title, where = "File records", "storage shelf"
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
			where = BuildingNames.Get(code) .. " — archive shelf"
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

local function stopDrag()
	dragging = nil
	dragStart = nil
	for _, view in slotViews do
		view.button.BackgroundTransparency = 1
	end
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	stopDrag()
	selected = nil
	local area = stage:FindFirstChild("ModalArea") :: TextButton
	area.Modal = false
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
	selected = nil
	lockUntil = 0
	stopDrag()
	local r = saved[id] or makeRound()
	saved[id] = r
	round = r
	if isDemo then
		setDoing("File records", "Building 07 · storage shelf")
	else
		readTask(id)
	end
	renderRound(false)
	root.Visible = true
	scale.Scale = fitScale.Scale * 0.96
	local area = stage:FindFirstChild("ModalArea") :: TextButton
	area.Modal = true -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra để kéo bìa
end

local function quit(now: number)
	if not open or finishing then
		return
	end
	if not demo then
		report(currentId, "Fail")
	end
	close("Exited · placed folders kept", nil, now)
end

local function finish()
	finishing = true
	saved[currentId] = nil
	task.delay(0.3, function()
		showToast("All files shelved", LOOK.OkColor, os.clock())
	end)
	local id = currentId
	if demo then
		task.delay(1.4, function()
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
	task.delay(math.max(wait, 0) + 1.4, function()
		if open and currentId == id and finishing then
			close(nil, nil, os.clock())
		end
	end)
end

local function puff(x: number, y: number)
	for _ = 1, 6 do
		local d = dusts[dustNext]
		dustNext = dustNext % #dusts + 1
		local size = rng:NextNumber(8, 14)
		d.Size = UDim2.fromOffset(size, size)
		d.Position = UDim2.fromOffset(x + rng:NextNumber(-15, 15), y)
		d.ImageTransparency = 0.4
		d.Visible = true
		tween(d, rng:NextNumber(0.6, 0.9), {
			Position = UDim2.fromOffset(x + rng:NextNumber(-25, 25), y - rng:NextNumber(10, 30)),
			ImageTransparency = 1,
			Size = UDim2.fromOffset(size * 2, size * 2),
		}, 0, Enum.EasingStyle.Quad)
	end
end

local function flashTag(i: number, color: Color3, shake: boolean)
	local view = slotViews[i]
	view.stroke.Color = color
	view.stroke.Transparency = 0
	tween(view.stroke, 0.5, { Transparency = 1 })
	if shake then
		local cx, _, _, tagY = slotPos(i)
		local base = UDim2.fromOffset(cx - LOOK.ShelfLabel.X / 2, tagY)
		view.tag.Position = base + UDim2.fromOffset(-3, 0)
		tween(view.tag, 0.25, { Position = base }, 0, Enum.EasingStyle.Elastic)
	end
end

-- Thử xếp bìa k vào ngăn i
local function attempt(k: number, i: number, now: number)
	local r = round
	if r == nil or finishing or now < lockUntil then
		return
	end
	local f, s = r.folders[k], r.slots[i]
	if f == nil or s == nil or f.slot ~= nil or s.filled then
		return
	end
	selected = nil
	if s.label == f.label then
		s.filled = true
		f.slot = i
		local cx, _, floor = slotPos(i)
		puff(cx, floor - 6)
		flashTag(i, LOOK.DoneColor, false)
		Audio.Play2D("Mot_DatThung") -- (Nam 14/12) âm xếp đúng ngăn
		renderRound(true)
		if placedCount() >= #r.folders then
			finish()
		end
	else
		lockUntil = now + RULES.WrongLockSeconds
		flashTag(i, LOOK.WrongColor, true)
		Audio.Play2D("Mot_BamSai") -- (Nam 14/12) âm xếp sai ngăn
		renderRound(true)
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
	task.delay(1, function()
		close("Interrupted · placed folders kept", LOOK.AlertColor, os.clock())
	end)
end

-- Toạ độ con trỏ trong khu chơi
local function stagePoint(): Vector2?
	local p = pointer
	if p == nil or stage.AbsoluteSize.X <= 0 then
		return nil
	end
	return (p - stage.AbsolutePosition) / stage.AbsoluteSize * Vector2.new(LOOK.Stage.W, LOOK.Stage.H)
end

local function slotAt(at: Vector2): number?
	for i = 1, RULES.Slots do
		local cx, top, floor = slotPos(i)
		if math.abs(at.X - cx) <= LOOK.SlotWidth / 2 and at.Y >= top and at.Y <= floor + 14 then
			return i
		end
	end
	return nil
end

local function release(now: number)
	local k = dragging
	if k == nil then
		return
	end
	local moved = if pointer and dragStart then (pointer - dragStart).Magnitude else 0
	stopDrag()
	if moved < RULES.DragThreshold then
		selected = if selected == k then nil else k -- chỉ bấm: chọn bìa, bấm ngăn sau
		renderRound(true)
		return
	end
	local at = stagePoint()
	local i = at and slotAt(at)
	if i then
		attempt(k, i, now)
	end
	renderRound(true) -- hụt hoặc sai: bìa trượt về thùng
end

-- Một bìa hồ sơ: nút màu (hoặc ảnh tô màu) + nhãn gáy + lỗ xỏ ngón tay
local function makeFolder(name: string, parent: Instance): (TextButton, TextLabel)
	local look = LOOK
	local button = Instance.new("TextButton")
	button.Name = name
	button.Text = ""
	button.AutoButtonColor = false
	button.Size = UDim2.fromOffset(look.Folder.X, look.Folder.Y)
	button.BorderSizePixel = 0
	button.Parent = parent
	if look.FolderImage ~= "" then
		button.BackgroundTransparency = 1
		local img = image("Image", look.FolderImage, button, look.Folder)
		img.ScaleType = Enum.ScaleType.Stretch
	else
		button.BackgroundTransparency = 0
		corner(button, 2)
		local shade = Instance.new("UIGradient")
		shade.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(225, 225, 225)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(150, 150, 150)),
		})
		shade.Parent = button
		local hole = block("Hole", button, 12, 67, 11, 11, Color3.fromRGB(42, 42, 42), 2)
		corner(hole, 6)
	end
	local sl = look.SpineLabel
	local tag: GuiObject
	if look.SpineLabelImage ~= "" then
		tag = image("Label", look.SpineLabelImage, button, Vector2.new(sl.W, sl.H))
	else
		tag = block("Label", button, 0, 0, sl.W, sl.H, look.PaperColor, 2)
	end
	tag.Position = UDim2.fromOffset(sl.X, sl.Y)
	tag.ZIndex = 2
	local text = inkText(tag, 14)
	text.ZIndex = 3
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Thickness = 2
	stroke.Color = look.HotColor
	stroke.Transparency = 1
	stroke.Parent = button
	return button, text
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Shelf", look.Size, Vector2.zero, ctx.gui)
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
	local exitText = label("ExitText", root, 14)
	exitText.Text = "Exit"
	exitText.TextTransparency = look.Muted
	exitText.TextXAlignment = Enum.TextXAlignment.Right
	exitText.AnchorPoint = Vector2.new(1, 0)
	exitText.Position = UDim2.fromOffset(look.Size.X - 16, 10)
	exitText.Size = UDim2.fromOffset(44, 20)
	keyChip("Q", root, UDim2.fromOffset(look.Size.X - 16 - 44 - 28, 9), 22)
	Util.touchExit(ctx, root, look.Size.X)

	local st = look.Stage
	stage = plainFrame("Stage", Vector2.new(st.W, st.H), Vector2.new(st.X, st.Y), root)
	-- nút phủ cả khu chơi chỉ để thả chuột (Modal), nằm dưới mọi thứ
	local area = Instance.new("TextButton")
	area.Name = "ModalArea"
	area.Text = ""
	area.AutoButtonColor = false
	area.BackgroundTransparency = 1
	area.Size = UDim2.fromScale(1, 1)
	area.ZIndex = 0
	area.Parent = stage

	-- Kệ
	if look.ShelfImage ~= "" then
		local shelf = image("ShelfImage", look.ShelfImage, stage, Vector2.new(st.W, 240))
		shelf.ScaleType = Enum.ScaleType.Stretch
		shelf.ZIndex = 1
	else
		block("Back", stage, 20, 16, 400, 204, look.SteelDark, 1)
		block("Top", stage, 0, 0, st.W, 16, look.SteelColor, 1)
		block("PostLeft", stage, 0, 0, 20, 240, look.SteelColor, 1)
		block("PostRight", stage, st.W - 20, 0, 20, 240, look.SteelColor, 1)
		block("Board1", stage, 0, 112, st.W, 12, look.SteelColor, 1)
		block("Board2", stage, 0, 220, st.W, 20, look.SteelColor, 1)
	end

	for i = 1, RULES.Slots do
		local cx, top, floor, tagY = slotPos(i)
		-- vùng bấm ngăn
		local button = Instance.new("TextButton")
		button.Name = "Slot" .. i
		button.Text = ""
		button.AutoButtonColor = false
		button.BackgroundColor3 = look.HotColor
		button.BackgroundTransparency = 1
		button.BorderSizePixel = 0
		button.Position = UDim2.fromOffset(cx - look.SlotWidth / 2, top)
		button.Size = UDim2.fromOffset(look.SlotWidth, floor - top)
		button.ZIndex = 2
		button.Parent = stage
		-- hồ sơ cũ có sẵn
		local old = plainFrame("Old" .. i, look.Folder, Vector2.zero, stage)
		local oldPos = slotFolderPos(i)
		old.Position = UDim2.fromOffset(oldPos.X, oldPos.Y)
		old.ZIndex = 3
		old.Interactable = false
		local oldButton, _ = makeFolder("Folder", old)
		oldButton.Interactable = false
		oldButton.ZIndex = 3
		oldButton.BackgroundColor3 = look.OldColor
		local oldImage = oldButton:FindFirstChild("Image") :: ImageLabel?
		if oldImage then
			oldImage.ImageColor3 = look.OldColor
		end
		-- nhãn năm trên mép ván
		local tag: GuiObject
		if look.ShelfLabelImage ~= "" then
			tag = image("Tag" .. i, look.ShelfLabelImage, stage, look.ShelfLabel)
		else
			tag = block("Tag" .. i, stage, 0, 0, look.ShelfLabel.X, look.ShelfLabel.Y, look.PaperColor, 5)
			corner(tag, 2)
		end
		tag.Position = UDim2.fromOffset(cx - look.ShelfLabel.X / 2, tagY)
		tag.ZIndex = 5
		inkText(tag, 14)
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = 2
		stroke.Transparency = 1
		stroke.Parent = tag
		slotViews[i] = { button = button, tag = tag, stroke = stroke, old = old }
		local index = i
		button.InputBegan:Connect(function(input: InputObject)
			if not open or dragging ~= nil or selected == nil then
				return
			end
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				attempt(selected :: number, index, os.clock())
			end
		end)
	end

	-- Bìa mang về (tối đa 8 khung, dùng theo RULES.Folders)
	for k = 1, 8 do
		local button, text = makeFolder("Folder" .. k, stage)
		button.ZIndex = 6
		button.Visible = false
		folderViews[k] = { button = button, text = text, home = Vector2.zero, data = nil }
		local index = k
		button.InputBegan:Connect(function(input: InputObject)
			if not open or finishing then
				return
			end
			local view = folderViews[index]
			if view.data == nil or view.data.slot ~= nil then
				return
			end
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				dragging = index
				dragStart = pointer
				local at = stagePoint()
				local pos = Vector2.new(button.Position.X.Offset, button.Position.Y.Offset)
				dragOffset = if at then at - pos else Vector2.new(look.Folder.X / 2, 20)
			end
		end)
	end

	-- Thùng carton che nửa dưới các bìa
	local c = look.Crate
	local crate: GuiObject
	if look.CrateImage ~= "" then
		crate = image("Crate", look.CrateImage, stage, Vector2.new(st.W, c.H))
		crate.Position = UDim2.fromOffset(0, c.Y)
	else
		crate = block("Crate", stage, 0, c.Y, st.W, c.H, look.CardboardColor, 8)
		corner(crate, 4)
		local writing = inkText(crate, 17)
		writing.Text = "FILES – ARCHIVE"
		writing.TextXAlignment = Enum.TextXAlignment.Left
		writing.Position = UDim2.fromOffset(18, 0)
		writing.TextTransparency = 0.25
		writing.Rotation = -2
	end
	crate.ZIndex = 8

	for i = 1, 12 do
		local d = image("Dust" .. i, look.DustImage, stage, Vector2.new(10, 10))
		d.AnchorPoint = Vector2.new(0.5, 0.5)
		d.ImageColor3 = Color3.fromRGB(240, 238, 228)
		d.Visible = false
		d.ZIndex = 9
		dusts[i] = d
	end

	-- Hàng dưới: biểu tượng kéo + "Xếp đúng năm", chấm số bìa đã xếp
	local fy = st.Y + st.H + 8
	local hint = image("Hint", look.HintImage, root, Vector2.new(26, 26))
	hint.Position = UDim2.fromOffset(st.X, fy)
	local hintText = label("HintText", root)
	hintText.Text = "Match the year"
	hintText.Position = UDim2.fromOffset(st.X + 34, fy)
	hintText.Size = UDim2.fromOffset(200, 26)
	for i = 1, 8 do
		local dot = plainFrame("Dot" .. i, Vector2.new(12, 12), Vector2.new(st.X + st.W - 8 * 18 + (i - 1) * 18, fy + 7), root)
		dot.BackgroundColor3 = look.DoneColor
		corner(dot, 6)
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = 1.5
		stroke.Color = look.TextColor
		stroke.Transparency = 0.35
		stroke.Parent = dot
		dots[i] = dot
	end

	-- Thông báo ngắn ngay trên mép trên panel, sống cả khi panel đã đóng
	local toastOffset = Vector2.new(look.Offset.X, look.Offset.Y - look.Size.Y * look.AnchorPoint.Y - 8)
	local toastHolder = plainFrame("ShelfToast", Vector2.new(look.Size.X, 28), Vector2.zero, ctx.gui)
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

	-- bìa đang kéo đi theo chuột, ngăn dưới con trỏ sáng lên
	local k = dragging
	if k then
		local moved = if pointer and dragStart then (pointer - dragStart).Magnitude else 0
		local at = stagePoint()
		if moved >= RULES.DragThreshold and at then
			local view = folderViews[k]
			local pos = at - dragOffset
			view.button.Position = UDim2.fromOffset(pos.X, pos.Y)
			view.button.ZIndex = 12
			view.button.Rotation = -4
			local hot = slotAt(at)
			local r = round
			for i, slot in slotViews do
				local free = r ~= nil and not r.slots[i].filled
				slot.button.BackgroundTransparency = if i == hot and free then 0.88 else 1
			end
		end
	end
	for i, view in folderViews do
		if dragging ~= i and view.button.Rotation ~= 0 then
			view.button.Rotation = 0
		end
	end
end

local function trackHumanoid(character: Model?)
	humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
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
			close("Interrupted · placed folders kept", LOOK.AlertColor, now)
		end
	end
end

function Shelf.Build(ctx: Util.Context)
	build(ctx)
end

function Shelf.Start(ctx: Util.Context)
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
	UserInputService.InputEnded:Connect(function(inputObject: InputObject)
		local t = inputObject.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			release(os.clock())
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
		command.Name = "ShelfDemoCommand"
		command.PrimaryAlias = "/xep"
		command.Triggered:Connect(function(_source: TextSource, text: string)
			local arg = string.lower(string.match(text, "^%S+%s+(%S+)") or "")
			local now = os.clock()
			if arg == "quai" then
				monsterNear(now)
			elseif arg == "moi" then
				saved.demo = nil
				close(nil, nil, now)
				openGame("demo", true)
			elseif open then
				quit(now)
			else
				openGame("demo", true)
			end
		end)
		command.Parent = TextChatService
	end
end

function Shelf.Render(dt: number, now: number)
	render(dt, now)
end

return Shelf
