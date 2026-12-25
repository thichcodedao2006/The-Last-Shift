--!strict
-- Controllers/Presentation/MinigameUI/Find (cụm K7 Trình bày, phía client)
-- Mini game Tìm đúng (MG4) · Treo chìa xe lên đúng móc ở tủ chìa (bước 2 của task phụ Thu chìa xe).
--   Panel căng giữa màn hình: dải "Đang làm" + [Q] Thoát → cột chìa đang cầm (mỗi chìa đeo thẻ ghi biển số)
--   → tủ chìa tối với 10 móc, trên mỗi móc dán nhãn biển số; chỉ có vùng sáng tròn đi theo chuột mới đọc được
--   → hàng dưới: biểu tượng kéo + "Hang each key on its hook", chấm số chìa đã treo.
--   Luật: kéo chìa thả vào móc có nhãn trùng biển số (hoặc bấm chìa rồi bấm móc). Đúng thì chìa bám móc;
--   sai thì chìa về tay, móc rung đỏ, khoá thao tác 0,5 giây, không mất gì. Treo hết chìa là xong.
--   Nhãn nhiễu được sinh gần giống biển số đúng (đổi chỗ hai số, đổi một số, đổi seri) nên phải đọc kỹ.
--   Thoát (Q hoặc di chuyển) gửi "Fail"; chìa đã treo và cách xếp tủ giữ ở client cho lần sau.
--
-- Biển số do client tự sinh (server chưa lưu biển số của xe đã rút). Số chìa = số chìa bước 1 của mẫu task
-- (Defs.TaskTemplates[MauTask].Steps[1]), mặc định 3.
-- Nối với server giống Twist: InteractMinigame = "MG4" thì mở; xong thì chờ tới InteractEnd rồi Minigame.Report "Done".
-- Bản chơi thử không cần server: lệnh chat /tim (mở hoặc đóng), /tim quai (giả lập quái tới gần).
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Defs = require(ReplicatedStorage.Shared.Defs)
local Util = require(script.Parent.Util)
local Audio = require(script.Parent.Parent.Audio)

local corner = Util.corner
local plainFrame = Util.plainFrame
local tween = Util.tween

local player = Players.LocalPlayer

local Find = {}

local KIND = "MG4"

-- Số luật. Khi nhóm thống nhất thì chuyển vào Config.Task.Minigame
local RULES = {
	Hooks = 10, -- số móc trong tủ (5 cột × 2 hàng)
	DefaultKeys = 3,
	WrongLockSeconds = 0.5,
	DragThreshold = 6, -- kéo quá bấy nhiêu px thì là kéo, không thì là bấm chọn
}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg 1120×600 dùng chung, co giãn bằng 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	CabinetImage = "rbxassetid://110573179088335", -- timdung_cabinet 760×520
	HookImage = "rbxassetid://94612708283746", -- timdung_hook 48×56
	LabelImage = "rbxassetid://117759380757288", -- timdung_label 128×44
	KeyImage = "rbxassetid://84752571512716", -- timdung_key 96×160
	TagImage = "rbxassetid://82421491329892", -- timdung_tag 96×72 trắng, code tô màu
	SpotImage = "rbxassetid://135849721310256", -- timdung_spot 512×512
	HintImage = "rbxassetid://130231721641474", -- timdung_hint_drag 80×80 trắng
	AnchorPoint = Vector2.new(0.5, 0.5),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, -40), -- nhích lên để mép dưới không đè tên vật phẩm trên hàng ô
	MinScale = 0.5,
	Scale = 2.15, -- (1.6 → 2.15, Thành 02/12) màn 1920×1080 panel cao ~2/3 màn hình, đọc rõ biển số
	Size = Vector2.new(520, 344),
	Hand = { X = 14, Y = 44, Gap = 86 }, -- cột chìa đang cầm, mỗi chìa một khung 100×80
	Cabinet = { X = 128, Y = 44, W = 380, H = 260 },
	-- Móc trong tủ: 5 cột × 2 hàng, toạ độ tính trong tủ (vùng trống của ảnh tủ: x 20–360, y 45–250)
	HookArea = { X = 20, W = 340, Rows = { 52, 152 } },
	Hook = Vector2.new(24, 28),
	Label = Vector2.new(64, 22),
	-- Chìa và thẻ: khoen chìa ở (24, 14) bán kính 11 trong ảnh chìa 48×80; lỗ thẻ ở (24, 10) trong ảnh thẻ 48×36
	Key = Vector2.new(48, 80),
	KeyRingBottom = Vector2.new(24, 25),
	Tag = Vector2.new(48, 36),
	TagHole = Vector2.new(24, 10),
	TagScale = 1.4, -- thẻ phóng to để biển số trên tay dễ đọc
	HungScale = 0.55, -- chìa đã treo trên móc thu nhỏ
	TagColors = Config.Task.KeyColors,
	SpotSize = 2.5, -- vùng sáng phóng to bấy nhiêu lần chiều rộng tủ
	PlateFont = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	PlateColor = Color3.fromRGB(38, 38, 40),
	DoneColor = Color3.fromRGB(63, 207, 90),
	WrongColor = Color3.fromRGB(255, 74, 58),
	SelectColor = Color3.fromRGB(255, 170, 40),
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

type KeyData = { plate: string, color: Color3, hung: boolean }
type HookData = { plate: string, key: number? } -- key: chỉ số chìa đã treo
type Round = { keys: { KeyData }, hooks: { HookData } }
type HookView = { button: TextButton, label: ImageLabel, labelBase: UDim2, stroke: UIStroke, hung: Frame }

local root: Frame
local scale: UIScale -- scale thật của panel = fitScale × pop
local fitScale: UIScale -- hệ số theo màn hình (ctx.addScaled ghi vào), không gắn vào đâu, chỉ giữ số
local pop = 1 -- hiệu ứng bật lên lúc mở: 0,96 → 1
local toast: TextLabel
local cardStroke: UIStroke
local doing: TextLabel
local cabinet: TextButton
local spot: ImageLabel
local handViews: { { frame: TextButton, stroke: UIStroke } } = {}
local hookViews: { HookView } = {}
local ghost: Frame
local dots: { Frame } = {}

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local round: Round? = nil
local saved: { [string]: Round } = {}
local selected: number? = nil
local dragging = false
local dragStart: Vector2? = nil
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

-- Chữ biển số tự co cho vừa khung
local function plateText(parent: Instance, position: Vector2, size: Vector2): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = "Plate"
	t.BackgroundTransparency = 1
	t.FontFace = LOOK.PlateFont
	t.TextScaled = true
	t.TextColor3 = LOOK.PlateColor
	t.Position = UDim2.fromOffset(position.X, position.Y)
	t.Size = UDim2.fromOffset(size.X, size.Y)
	t.ZIndex = 3
	t.Parent = parent
	return t
end

-- Một chìa đeo thẻ: thẻ phía trước, lỗ thẻ trùng đáy khoen chìa. Trả về khung và chữ biển số
local function keyWithTag(name: string, parent: Instance, scaleBy: number): (Frame, TextLabel, ImageLabel)
	local s = scaleBy
	local tagSize = LOOK.Tag * LOOK.TagScale * s
	local keyPos = Vector2.new(26, 0) * s
	local hole = LOOK.TagHole * LOOK.TagScale * s
	local tagPos = keyPos + LOOK.KeyRingBottom * s - hole
	local frame = plainFrame(name, Vector2.new(100, 80) * s, Vector2.zero, parent)
	local key = image("Key", LOOK.KeyImage, frame, LOOK.Key * s)
	key.Position = UDim2.fromOffset(keyPos.X, keyPos.Y)
	local tag = image("Tag", LOOK.TagImage, frame, tagSize)
	tag.Position = UDim2.fromOffset(tagPos.X, tagPos.Y)
	tag.ZIndex = 2
	-- vùng chữ ở nửa dưới thẻ (ảnh thẻ: phần trống khoảng 70×28 trên 96×72)
	local plate = plateText(frame, tagPos + Vector2.new(tagSize.X * 0.14, tagSize.Y * 0.42), Vector2.new(tagSize.X * 0.72, tagSize.Y * 0.36))
	return frame, plate, tag
end

local function showToast(text: string, color: Color3?, now: number)
	toast.Text = text
	toast.TextColor3 = color or LOOK.TextColor
	toastUntil = now + LOOK.ToastSeconds
end

local function setDoing(title: string, where: string)
	doing.Text = string.format('<b>%s</b><font transparency="%.2f"> · %s</font>', title, LOOK.Muted, where)
end

-- Biển số xe máy kiểu "59X1-234.56"
local PROVINCES = { "29", "30", "43", "47", "51", "59", "60", "61", "72", "92" }
local SERIES = { "X1", "F2", "K1", "H3", "B2", "P1", "N1", "T3" }

local function randomPlate(): string
	return string.format(
		"%s%s-%03d.%02d",
		PROVINCES[rng:NextInteger(1, #PROVINCES)],
		SERIES[rng:NextInteger(1, #SERIES)],
		rng:NextInteger(100, 999),
		rng:NextInteger(0, 99)
	)
end

-- Biển nhiễu gần giống: đổi chỗ hai số liền nhau, đổi một số, hoặc đổi seri
local function nearPlate(plate: string): string
	local chars = string.split(plate, "")
	local digits = {}
	for i = 6, #chars do
		if string.match(chars[i], "%d") then
			table.insert(digits, i)
		end
	end
	local mode = rng:NextInteger(1, 3)
	if mode == 1 then
		local k = rng:NextInteger(1, #digits - 1)
		local a, b = digits[k], digits[k + 1]
		chars[a], chars[b] = chars[b], chars[a]
	elseif mode == 2 then
		local i = digits[rng:NextInteger(1, #digits)]
		chars[i] = tostring((tonumber(chars[i]) :: number + rng:NextInteger(1, 9)) % 10)
	else
		local series = SERIES[rng:NextInteger(1, #SERIES)]
		chars[3], chars[4] = string.sub(series, 1, 1), string.sub(series, 2, 2)
	end
	return table.concat(chars)
end

local function makeRound(count: number): Round
	local used: { [string]: boolean } = {}
	local keys: { KeyData } = {}
	local plates: { string } = {}
	local function add(plate: string): boolean
		if used[plate] then
			return false
		end
		used[plate] = true
		table.insert(plates, plate)
		return true
	end
	for i = 1, count do
		local plate = randomPlate()
		while used[plate] do
			plate = randomPlate()
		end
		add(plate)
		keys[i] = { plate = plate, color = LOOK.TagColors[(i - 1) % #LOOK.TagColors + 1], hung = false }
	end
	-- mỗi biển đúng có 1–2 biển nhiễu gần giống, còn lại là biển ngẫu nhiên
	for _, k in keys do
		for _ = 1, rng:NextInteger(1, 2) do
			if #plates < RULES.Hooks then
				local tries = 0
				while not add(nearPlate(k.plate)) and tries < 10 do
					tries += 1
				end
			end
		end
	end
	while #plates < RULES.Hooks do
		add(randomPlate())
	end
	-- xáo vị trí móc
	for i = #plates, 2, -1 do
		local j = rng:NextInteger(1, i)
		plates[i], plates[j] = plates[j], plates[i]
	end
	local hooks: { HookData } = {}
	for i, plate in plates do
		hooks[i] = { plate = plate, key = nil }
	end
	return { keys = keys, hooks = hooks }
end

local function hungCount(): number
	local r = round
	if r == nil then
		return 0
	end
	local n = 0
	for _, k in r.keys do
		if k.hung then
			n += 1
		end
	end
	return n
end

local function renderRound()
	local r = round
	if r == nil then
		return
	end
	for i, view in handViews do
		local k = r.keys[i]
		view.frame.Visible = k ~= nil and not k.hung
		if k then
			local frame = view.frame:FindFirstChild("Item") :: Frame
			local plate = frame:FindFirstChild("Plate") :: TextLabel
			local tag = frame:FindFirstChild("Tag") :: ImageLabel
			plate.Text = k.plate
			tag.ImageColor3 = k.color
		end
		view.stroke.Transparency = if selected == i then 0 else 1
	end
	for i, view in hookViews do
		local h = r.hooks[i]
		view.button.Visible = h ~= nil
		if h then
			local plate = view.label:FindFirstChild("Plate") :: TextLabel
			plate.Text = h.plate
			view.hung.Visible = h.key ~= nil
			if h.key then
				local k = r.keys[h.key]
				local hungPlate = view.hung:FindFirstChild("Plate", true) :: TextLabel
				local hungTag = view.hung:FindFirstChild("Tag", true) :: ImageLabel
				hungPlate.Text = k.plate
				hungTag.ImageColor3 = k.color
			end
		end
	end
	local n = hungCount()
	for i, dot in dots do
		dot.Visible = i <= #r.keys
		dot.BackgroundTransparency = if i <= n then 0 else 1
	end
	local total = #r.keys
	setDoing("Return the car keys", string.format("Key cabinet — hook %d/%d", math.min(n + 1, total), total))
end

-- Số chìa của task: lấy số vật bước 1 trong mẫu task của node, không có thì mặc định
local function keyCount(id: string): number
	for _, inst in CollectionService:GetTagged("Interactable") do
		if inst:GetAttribute("InteractId") == id then
			local template = inst:GetAttribute("MauTask")
			local templates = (Defs :: any).TaskTemplates
			local def = if typeof(template) == "string" and templates then templates[template] else nil
			local first = def and def.Steps and def.Steps[1]
			if typeof(first) == "number" and first > 0 then
				return math.min(first, #handViews)
			end
			break
		end
	end
	return RULES.DefaultKeys
end

local function report(id: string, result: string)
	local minigame = controllers.Minigame
	if minigame and minigame.Report then
		minigame.Report(id, result)
	end
end

-- Báo server đã treo xong chìa thứ `index` (tủ chìa 41 hiện chìa cùng màu)
local function progress(id: string, index: number)
	local minigame = controllers.Minigame
	if minigame and minigame.Progress then
		minigame.Progress(id, index)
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

local function stopDrag()
	dragging = false
	dragStart = nil
	ghost.Visible = false
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	stopDrag()
	selected = nil
	cabinet.Modal = false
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
	local node = if isDemo then nil else nodeOf(id)
	if node and node:GetAttribute("TienDoPhan") == nil then
		saved[id] = nil -- server đã xoá tiến độ (task lùi bước): bỏ lượt treo dở cũ
	end
	local r = saved[id] or makeRound(if isDemo then RULES.DefaultKeys else keyCount(id))
	saved[id] = r
	round = r
	renderRound()
	root.Visible = true
	pop = 0.96
	scale.Scale = fitScale.Scale * pop
	cabinet.Modal = true -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra để kéo chìa
end

local function quit(now: number)
	if not open or finishing then
		return
	end
	if not demo then
		report(currentId, "Fail")
	end
	close("Left · hung keys stay", nil, now)
end

local function finish(now: number)
	finishing = true
	saved[currentId] = nil
	local r = round
	showToast(string.format("All %d keys hung", if r then #r.keys else 0), LOOK.OkColor, now)
	if demo then
		task.delay(1, function()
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
	task.delay(math.max(wait, 0) + 1, function()
		if open and currentId == id and finishing then
			close(nil, nil, os.clock())
		end
	end)
end

-- Thử treo chìa vào móc
local function attempt(keyIndex: number, hookIndex: number, now: number)
	local r = round
	if r == nil or finishing or now < lockUntil then
		return
	end
	local k, h = r.keys[keyIndex], r.hooks[hookIndex]
	if k == nil or h == nil or k.hung or h.key ~= nil then
		return
	end
	local view = hookViews[hookIndex]
	if h.plate == k.plate then
		k.hung = true
		h.key = keyIndex
		if not demo then 
			progress(currentId, keyIndex) 
		end
		selected = nil
		view.stroke.Color = LOOK.DoneColor
		view.stroke.Transparency = 0
		tween(view.stroke, 0.6, { Transparency = 1 })
		renderRound()
		if hungCount() >= #r.keys then
			finish(now)
		end
	else
		lockUntil = now + RULES.WrongLockSeconds
		view.stroke.Color = LOOK.WrongColor
		view.stroke.Transparency = 0
		tween(view.stroke, 0.5, { Transparency = 1 })
		view.label.Position = view.labelBase + UDim2.fromOffset(-4, 0)
		tween(view.label, 0.3, { Position = view.labelBase }, 0, Enum.EasingStyle.Elastic)
		renderRound()
	end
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
		close("Interrupted · hung keys stay", LOOK.AlertColor, os.clock())
	end)
end

-- Toạ độ con trỏ trong panel (px thiết kế)
local function panelPoint(): Vector2?
	local p = pointer
	if p == nil or root.AbsoluteSize.X <= 0 then
		return nil
	end
	return (p - root.AbsolutePosition) / root.AbsoluteSize * LOOK.Size
end

-- Móc dưới con trỏ (theo vùng bấm của móc)
local function hookAtPointer(): number?
	local p = pointer
	if p == nil then
		return nil
	end
	for i, view in hookViews do
		if view.button.Visible then
			local pos, size = view.button.AbsolutePosition, view.button.AbsoluteSize
			if p.X >= pos.X and p.Y >= pos.Y and p.X <= pos.X + size.X and p.Y <= pos.Y + size.Y then
				return i
			end
		end
	end
	return nil
end

local function release(now: number)
	local index = selected
	if not dragging or index == nil then
		return
	end
	local moved = pointer and dragStart and (pointer - dragStart).Magnitude or 0
	stopDrag()
	if moved < RULES.DragThreshold then
		return -- chỉ bấm: giữ chọn, bấm móc sau
	end
	local hook = hookAtPointer()
	if hook then
		attempt(index, hook, now)
	end
	if round and round.keys[index] and round.keys[index].hung == false then
		selected = nil -- kéo hụt: chìa về tay
		renderRound()
	end
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Find", look.Size, Vector2.zero, ctx.gui)
	root.AnchorPoint = look.AnchorPoint
	root.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	root.Visible = false
	scale = Instance.new("UIScale")
	scale.Parent = root
	-- Trước đây addScaled ghi thẳng vào `scale` rồi hiệu ứng bật lên kéo scale về 1 mỗi frame, nên Scale bị bỏ qua
	-- (panel luôn 520×344 px). Giờ addScaled ghi vào fitScale, scale = fitScale × pop.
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

	-- Cột chìa đang cầm
	for i = 1, 3 do
		local slot = Instance.new("TextButton")
		slot.Name = "Hand" .. i
		slot.Text = ""
		slot.AutoButtonColor = false
		slot.BackgroundColor3 = Color3.new(0, 0, 0)
		slot.BackgroundTransparency = 0.7
		slot.Position = UDim2.fromOffset(look.Hand.X, look.Hand.Y + (i - 1) * look.Hand.Gap)
		slot.Size = UDim2.fromOffset(100, 80)
		slot.Parent = root
		corner(slot, 8)
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = 2
		stroke.Color = look.SelectColor
		stroke.Transparency = 1
		stroke.Parent = slot
		keyWithTag("Item", slot, 1)
		handViews[i] = { frame = slot, stroke = stroke }
		local index = i
		slot.InputBegan:Connect(function(input: InputObject)
			if not open or finishing then
				return
			end
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				local k = round and round.keys[index]
				if k and not k.hung and selected ~= index then
					Audio.Play2D("Mot_LayChia") -- cầm chìa lên (bấm lại chìa đang cầm thì không kêu lại)
				end
				selected = index
				dragging = true
				dragStart = pointer
				renderRound()
			end
		end)
	end

	-- Tủ chìa: ảnh tủ, móc + nhãn, chìa đã treo, rồi lớp tối có vùng sáng theo chuột
	local c = look.Cabinet
	cabinet = Instance.new("TextButton")
	cabinet.Name = "Cabinet"
	cabinet.Text = ""
	cabinet.AutoButtonColor = false
	cabinet.BackgroundTransparency = 1
	cabinet.ClipsDescendants = true
	cabinet.Position = UDim2.fromOffset(c.X, c.Y)
	cabinet.Size = UDim2.fromOffset(c.W, c.H)
	cabinet.Parent = root
	corner(cabinet, 6)
	local cabinetImage = image("Image", look.CabinetImage, cabinet, Vector2.new(c.W, c.H))
	cabinetImage.ScaleType = Enum.ScaleType.Stretch

	local cols = math.ceil(RULES.Hooks / #look.HookArea.Rows)
	local colW = look.HookArea.W / cols
	for i = 1, RULES.Hooks do
		local col = (i - 1) % cols
		local row = math.floor((i - 1) / cols) + 1
		local cx = look.HookArea.X + colW * (col + 0.5)
		local top = look.HookArea.Rows[row]
		local button = Instance.new("TextButton")
		button.Name = "Hook" .. i
		button.Text = ""
		button.AutoButtonColor = false
		button.BackgroundTransparency = 1
		button.Position = UDim2.fromOffset(cx - colW / 2, top - 4)
		button.Size = UDim2.fromOffset(colW, 96)
		button.ZIndex = 2
		button.Parent = cabinet
		local lx = colW / 2 - look.Label.X / 2
		local tag = image("Label", look.LabelImage, button, look.Label)
		local labelBase = UDim2.fromOffset(lx, 4)
		tag.Position = labelBase
		plateText(tag, Vector2.new(5, 3), Vector2.new(look.Label.X - 10, look.Label.Y - 6))
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = 2
		stroke.Transparency = 1
		stroke.Parent = tag
		local hook = image("Hook", look.HookImage, button, look.Hook)
		hook.Position = UDim2.fromOffset(colW / 2 - look.Hook.X / 2, 4 + look.Label.Y + 2)
		-- chìa đã treo: khoen bám vào đầu móc
		local hung = keyWithTag("Hung", button, look.HungScale)
		local ring = (Vector2.new(26, 0) + look.KeyRingBottom) * look.HungScale
		hung.Position = UDim2.fromOffset(colW / 2 - ring.X, 4 + look.Label.Y + look.Hook.Y - 10)
		hung.Visible = false
		hookViews[i] = { button = button, label = tag, labelBase = labelBase, stroke = stroke, hung = hung }
		local index = i
		button.InputBegan:Connect(function(input: InputObject)
			if not open or dragging or selected == nil then
				return
			end
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				attempt(selected :: number, index, os.clock())
			end
		end)
	end

	local spotSize = c.W * look.SpotSize
	spot = image("Spot", look.SpotImage, cabinet, Vector2.new(spotSize, spotSize))
	spot.ScaleType = Enum.ScaleType.Stretch
	spot.AnchorPoint = Vector2.new(0.5, 0.5)
	spot.Position = UDim2.fromOffset(c.W / 2, c.H / 2)
	spot.ZIndex = 5
	spot.Interactable = false -- không chặn chuột bấm vào móc bên dưới

	-- Chìa đang kéo theo chuột
	ghost = keyWithTag("Ghost", root, 0.9)
	ghost.AnchorPoint = Vector2.new(0.5, 0.2)
	ghost.ZIndex = 10
	ghost.Visible = false
	ghost.Interactable = false

	-- Hàng dưới: biểu tượng kéo + "Hang each key on its hook", chấm số chìa đã treo
	local fy = c.Y + c.H + 10
	local hint = image("Hint", look.HintImage, root, Vector2.new(26, 26))
	hint.Position = UDim2.fromOffset(c.X, fy)
	local hintText = label("HintText", root)
	hintText.Text = "Hang each key on its hook"
	hintText.Position = UDim2.fromOffset(c.X + 34, fy)
	hintText.Size = UDim2.fromOffset(160, 26)
	for i = 1, 3 do
		local dot = plainFrame("Dot" .. i, Vector2.new(12, 12), Vector2.new(c.X + c.W - 3 * 20 + (i - 1) * 20, fy + 7), root)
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
	local toastHolder = plainFrame("FindToast", Vector2.new(look.Size.X, 28), Vector2.zero, ctx.gui)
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
	pop = Util.approach(pop, 1, 14, dt)
	scale.Scale = fitScale.Scale * pop

	local h = humanoid
	if h and h.MoveDirection.Magnitude > 0.1 and not finishing then
		quit(now)
		return
	end

	local at = panelPoint()
	if at then
		-- vùng sáng đi theo chuột trong tủ
		local c = LOOK.Cabinet
		spot.Position = UDim2.fromOffset(math.clamp(at.X - c.X, 0, c.W), math.clamp(at.Y - c.Y, 0, c.H))
		-- chìa đang kéo
		local moved = pointer and dragStart and (pointer - dragStart).Magnitude or 0
		ghost.Visible = dragging and moved >= RULES.DragThreshold
		if ghost.Visible then
			ghost.Position = UDim2.fromOffset(at.X, at.Y)
			local r = round
			local k = r and selected and r.keys[selected :: number]
			if k then
				(ghost:FindFirstChild("Plate") :: TextLabel).Text = k.plate;
				(ghost:FindFirstChild("Tag") :: ImageLabel).ImageColor3 = k.color
			end
		end
	end
end

local function trackHumanoid(character: Model?)
	humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
end

-- Toạ độ con trỏ cùng hệ với AbsolutePosition (gốc ở dưới thanh trên cùng, như Mouse.X/Y). GetMouseLocation
-- tính từ mép trên màn hình nên phải trừ GuiInset; trước đây cộng ngược lại nên chìa đang kéo và chỗ thả lệch
-- xuống dưới con trỏ đúng bằng chiều cao thanh trên (58 px).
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
			close("Interrupted · hung keys stay", LOOK.AlertColor, now)
		end
	end
end

function Find.Build(ctx: Util.Context)
	build(ctx)
end

function Find.Start(ctx: Util.Context)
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
		command.Name = "FindDemoCommand"
		command.PrimaryAlias = "/tim"
		command.Triggered:Connect(function(_source: TextSource, text: string)
			local arg = string.lower(string.match(text, "^%S+%s+(%S+)") or "")
			local now = os.clock()
			if arg == "quai" then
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

function Find.Render(dt: number, now: number)
	render(dt, now)
end

return Find
