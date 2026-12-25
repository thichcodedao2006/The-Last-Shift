--!strict
-- Controllers/Presentation/MinigameUI/Repair (cụm K7 Trình bày, phía client)
-- Mini game Sửa tủ điện (MG13) · Thay cho giữ E lâu ở hộp cầu chì khi cúp điện và bước tắt tủ điện (tủ loa).
--   Panel căng giữa màn hình: dải "Đang làm" + [Q] Thoát → hai tầng xếp trên dưới → hàng gợi ý.
--   Tầng trên · Cầu dao: 5 cần gạt, mỗi cần bật tắt đèn của nó; lúc mở có vài đèn tắt ngẫu nhiên (ít nhất 1).
--     Hai màn sóng nhiễu theo số đèn còn tắt; đủ 5 đèn xanh thì sóng phẳng, màn giữa báo ổn định.
--   Tầng dưới · Cân tụ: 3 vòng làm lần lượt. Cục chạy quanh vòng, khấc đỏ nằm ở góc ngẫu nhiên. Bấm vào vòng đang
--     sáng (chuột trái, chạm, hoặc Space) khi cục chạy nằm trong khấc (lệch tối đa RULES.Tolerance độ) thì vòng khoá.
--     Bấm trượt: vòng rung, khấc nhảy chỗ khác, cục chạy nhanh thêm RULES.MissBoost độ/giây.
--   Hai tầng làm theo thứ tự nào cũng được; xong cả hai là xong.
--   Thoát (Q hoặc di chuyển) gửi "Fail"; tiến độ (cần đã gạt, vòng đã khoá) giữ ở client theo vật cho lần sau.
--   Bản web đã duyệt 20/12 (artifact "Minigame sửa tủ điện", độ khó Thường).
--
-- Nối với server giống Pull: InteractMinigame = "MG13" thì mở; xong thì chờ tới InteractEnd rồi Minigame.Report "Done".
-- Server giao MG13 ở: hộp cầu chì trạm điện (EventDirector, Config.PowerOut.FuseMinigame) và node task có Kieu = "MG13".
-- Bản chơi thử không cần server: lệnh chat /suadien (mở hoặc đóng), /suadien quai (giả lập quái tới gần).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage.Shared.Config)
local Audio = require(script.Parent.Parent.Audio)
local BuildingNames = require(script.Parent.Parent.HUD.BuildingNames) -- tên toà hiển thị (tiếng Anh)
local Util = require(script.Parent.Util)

local corner = Util.corner
local plainFrame = Util.plainFrame
local tween = Util.tween

local player = Players.LocalPlayer

local Repair = {}

local KIND = "MG13"

-- Số luật (bản web, độ khó Thường). Khi nhóm thống nhất thì chuyển vào Config.Task.Minigame
local RULES = {
	Switches = 5,
	OffChance = 0.4, -- mỗi cần có bấy nhiêu phần trăm tắt lúc mở (luôn ít nhất 1 cần tắt)
	Tolerance = 11, -- độ lệch cho phép giữa cục chạy và khấc (độ)
	Speeds = { 150, 190, 230 }, -- độ/giây của cục chạy ở vòng 1, 2, 3
	MissBoost = 35, -- bấm trượt thì cục chạy nhanh thêm bấy nhiêu độ/giây (cộng dồn)
	MissJump = { 120, 240 }, -- bấm trượt thì khấc dời đi trong khoảng góc này
	MissLock = 0.25, -- khoá bấm bấy nhiêu giây sau một lần trượt
}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg 1120×600 dùng chung, co giãn bằng 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	AnchorPoint = Vector2.new(0.5, 0.5),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, 0),
	MinScale = 0.5,
	Scale = 1.3, -- căng giữa màn hình
	Size = Vector2.new(420, 486),
	Top = { X = 14, Y = 36, W = 392, H = 214 },
	Bottom = { X = 14, Y = 258, W = 392, H = 186 },
	ScopeH = 26,
	ScopeSegments = 28,
	Lever = Vector2.new(60, 86),
	LeverBase = 30,
	Lamp = 20,
	Ring = 92, -- đường kính vòng
	RingWidth = 10,
	Knob = Vector2.new(18, 10),
	Notch = Vector2.new(14, 14),
	Plate = Color3.fromRGB(122, 127, 119), -- mặt tầng
	PlateEdge = Color3.fromRGB(43, 46, 42),
	Glass = Color3.fromRGB(6, 9, 7),
	Wave = Color3.fromRGB(150, 230, 120),
	Ok = Color3.fromRGB(92, 255, 122),
	OkDim = Color3.fromRGB(30, 70, 38),
	Amber = Color3.fromRGB(255, 178, 56),
	Bad = Color3.fromRGB(255, 77, 61),
	Steel = Color3.fromRGB(205, 208, 200),
	SteelDark = Color3.fromRGB(110, 114, 106),
	Dark = Color3.fromRGB(28, 31, 27),
	RingColors = { Color3.fromRGB(255, 197, 46), Color3.fromRGB(58, 123, 255), Color3.fromRGB(63, 224, 208) },
	TextColor = Color3.fromRGB(241, 241, 238),
	OkColor = Color3.fromRGB(157, 255, 180),
	AlertColor = Color3.fromRGB(255, 138, 122),
	Muted = 0.4,
	Font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	KeyFont = Enum.Font.GothamBold,
	TextSize = 14,
	ToastSeconds = 1.6,
	ShakeSeconds = 0.3,
	SoundSwitch = "Mot_CongTac", -- AudioDefs.Sounds: gạt cần
	SoundLock = "Mot_CauDao_Trung", -- vòng khoá
	SoundMiss = "Mot_CauDao_Trat", -- bấm trượt
	Demo = true,
}

type RingState = { angle: number, target: number, locked: boolean, boost: number }
type Progress = { switches: { boolean }, rings: { RingState }, active: number }
type LeverView = { button: TextButton, stick: Frame, lamp: Frame }
type RingView = {
	button: TextButton,
	holder: Frame,
	stroke: UIStroke,
	knob: Frame,
	notch: Frame,
	notchLight: Frame,
	bar: Frame,
	plate: TextLabel,
}

local root: Frame
local scale: UIScale -- scale thật = fitScale × pop (xem Lockpick)
local fitScale: UIScale -- addScaled ghi vào đây; render không được ghi đè
local toast: TextLabel
local cardStroke: UIStroke
local doing: TextLabel
local topStatus: TextLabel
local bottomStatus: TextLabel
local topLed: Frame
local bottomLed: Frame
local scopeMessage: TextLabel
local scopes: { { Frame } } = {}
local levers: { LeverView } = {}
local rings: { RingView } = {}
local catcher: TextButton -- nút trong suốt phủ panel, chỉ để Modal thả chuột

-- Trạng thái
local open = false
local demo = false
local currentId = ""
local state: Progress
local saved: { [string]: Progress } = {} -- tiến độ giữ lại theo vật (InteractId) khi thoát giữa chừng
local finishing = false
local missLockUntil = 0
local shakeRing = 0
local shakeUntil = 0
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

local function box(name: string, parent: Instance, x: number, y: number, w: number, h: number, color: Color3): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Position = UDim2.fromOffset(x, y)
	f.Size = UDim2.fromOffset(w, h)
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

local function stroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
	return s
end

local function round(f: GuiObject)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = f
end

-- Con của một nút không bắt chuột, để nút nhận cú bấm
local function passThrough(button: GuiButton)
	for _, d in button:GetDescendants() do
		if d:IsA("GuiObject") then
			d.Interactable = false
		end
	end
end

local function showToast(text: string, color: Color3?, now: number)
	toast.Text = text
	toast.TextColor3 = color or LOOK.TextColor
	toastUntil = now + LOOK.ToastSeconds
end

local function setDoing(title: string, where: string)
	doing.Text = string.format('<b>%s</b><font transparency="%.2f"> · %s</font>', title, LOOK.Muted, where)
end

local function play(id: string)
	Audio.Play2D(id)
end

-- Góc lệch nhỏ nhất giữa hai góc (độ)
local function angleGap(a: number, b: number): number
	return math.abs((a - b + 540) % 360 - 180)
end

local function fresh(): Progress
	local switches = {}
	local anyOff = false
	for i = 1, RULES.Switches do
		switches[i] = rng:NextNumber() >= RULES.OffChance
		anyOff = anyOff or not switches[i]
	end
	if not anyOff then
		switches[rng:NextInteger(1, RULES.Switches)] = false
	end
	local list: { RingState } = {}
	for i = 1, #RULES.Speeds do
		list[i] = { angle = rng:NextNumber(0, 360), target = rng:NextNumber(0, 360), locked = false, boost = 0 }
	end
	return { switches = switches, rings = list, active = 1 }
end

local function offCount(): number
	local n = 0
	for _, on in state.switches do
		if not on then
			n += 1
		end
	end
	return n
end

local function ringsDone(): boolean
	return state.active > #state.rings
end

-- Đặt một vật nhỏ lên vòng tại góc (0° = bên phải, chiều kim đồng hồ). UIStroke vẽ ra ngoài mép khung
-- nên tâm nét vòng nằm ở bán kính khung + nửa độ dày nét
local function placeOnRing(item: Frame, angle: number)
	local c = LOOK.Ring / 2
	local r = c + LOOK.RingWidth / 2
	local rad = math.rad(angle)
	item.Position = UDim2.fromOffset(c + math.cos(rad) * r, c + math.sin(rad) * r)
	item.Rotation = angle
end

-- Vẽ lại tầng trên từ state
local function refreshSwitches()
	for i, view in levers do
		local on = state.switches[i]
		local half = LOOK.LeverBase / 2
		view.stick.Position = UDim2.fromOffset(LOOK.Lever.X / 2, 6 + half) -- tâm đế; bật thì cần chĩa lên, tắt chĩa xuống
		view.stick.AnchorPoint = Vector2.new(0.5, if on then 1 else 0)
		view.lamp.BackgroundColor3 = if on then LOOK.Ok else LOOK.OkDim
		local glow = view.lamp:FindFirstChildOfClass("UIStroke")
		if glow then
			glow.Color = if on then LOOK.Ok else LOOK.Dark
			glow.Thickness = if on then 3 else 2
		end
	end
	local off = offCount()
	local ok = off == 0
	topLed.BackgroundColor3 = if ok then LOOK.Ok else LOOK.OkDim
	topStatus.Text = if ok then "Stable" else string.format("%d off", off)
	scopeMessage.Text = if ok then "VOLTAGE STABLE" else "Flip every light green"
	scopeMessage.TextColor3 = if ok then LOOK.Ok else LOOK.Amber
end

-- Vẽ lại tầng dưới từ state
local function refreshRings()
	local locked = 0
	for i, view in rings do
		local ring = state.rings[i]
		local active = i == state.active
		if ring.locked then
			locked += 1
		end
		view.button.Active = active
		view.stroke.Transparency = if ring.locked or active then 0 else 0.6
		view.notchLight.BackgroundColor3 = if ring.locked then LOOK.Ok else LOOK.Bad
		view.knob.Visible = ring.locked or active or i < state.active
		view.bar.Size = UDim2.fromScale(if ring.locked then 1 elseif active then 0.35 else 0, 1)
		view.plate.Text = if ring.locked then "Locked" elseif active then "Tuning" else "Wait"
		placeOnRing(view.notch, ring.target)
		placeOnRing(view.knob, ring.angle)
	end
	bottomLed.BackgroundColor3 = if ringsDone() then LOOK.Ok else LOOK.OkDim
	bottomStatus.Text = string.format("%d/%d", locked, #rings)
end

-- Tìm node đang tương tác để biết tên việc và toà
local function readTask(id: string)
	local title, where = "Fix the power", "electrical panel"
	local node: Instance? = nil
	for _, inst in CollectionService:GetTagged("Interactable") do
		if inst:GetAttribute("InteractId") == id then
			node = inst
			break
		end
	end
	if node == nil then
		setDoing(title, where)
		return
	end
	local building = node:GetAttribute("Building")
	if node:GetAttribute("Event") == "PowerFix" then
		title = "Replace the fuse"
	end
	local taskId = node:GetAttribute("TaskId")
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	local tasks = nightState and nightState:FindFirstChild("Tasks")
	local row = if tasks and typeof(taskId) == "string" then tasks:FindFirstChild(taskId) else nil
	if row then
		local t = row:GetAttribute("Title")
		if typeof(t) == "string" then
			title = t
		end
		building = row:GetAttribute("Building")
	end
	if typeof(building) == "string" then
		where = BuildingNames.Get(building) .. " — " .. where
	end
	setDoing(title, where)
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
		h:SetStateEnabled(Enum.HumanoidStateType.Jumping, enabled) -- Space dùng để bấm vòng
	end
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	catcher.Modal = false
	root.Visible = false
	setJump(true)
	if not finishing and not demo then
		saved[currentId] = state -- thoát giữa chừng: lần sau mở lại vật này thì làm tiếp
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
	missLockUntil = 0
	shakeUntil = 0
	state = (not isDemo and saved[id]) or fresh()
	saved[id] = nil
	if isDemo then
		setDoing("Replace the fuse", "Power Station — electrical panel")
	else
		readTask(id)
	end
	refreshSwitches()
	refreshRings()
	root.Visible = true
	scale.Scale = fitScale.Scale * 0.96
	catcher.Modal = true -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra để bấm
	setJump(false)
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
	task.delay(0.2, function()
		showToast("Power restored", LOOK.OkColor, os.clock())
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

local function checkDone()
	if not finishing and offCount() == 0 and ringsDone() then
		finish()
	end
end

local function toggle(i: number)
	if not open or finishing then
		return
	end
	state.switches[i] = not state.switches[i]
	play(LOOK.SoundSwitch)
	refreshSwitches()
	checkDone()
end

local function hit(now: number)
	if not open or finishing or ringsDone() or now < missLockUntil then
		return
	end
	local i = state.active
	local ring = state.rings[i]
	if angleGap(ring.angle, ring.target) <= RULES.Tolerance then
		ring.locked = true
		ring.angle = ring.target
		state.active += 1
		play(LOOK.SoundLock)
	else
		ring.boost += RULES.MissBoost
		ring.target = (ring.target + rng:NextNumber(RULES.MissJump[1], RULES.MissJump[2])) % 360
		missLockUntil = now + RULES.MissLock
		shakeRing = i
		shakeUntil = now + LOOK.ShakeSeconds
		play(LOOK.SoundMiss)
	end
	refreshRings()
	checkDone()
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

-- Một tầng: nền kim loại, tên, đèn báo, chữ trạng thái
local function deck(name: string, title: string, rect: { X: number, Y: number, W: number, H: number }): (Frame, Frame, TextLabel)
	local f = box(name, root, rect.X, rect.Y, rect.W, rect.H, LOOK.Plate)
	corner(f, 10)
	stroke(f, LOOK.PlateEdge, 2)
	local t = label("Title", f, 13)
	t.Text = title
	t.TextColor3 = LOOK.Dark
	t.TextStrokeTransparency = 1
	t.Position = UDim2.fromOffset(10, 6)
	t.Size = UDim2.fromOffset(160, 18)
	local led = box("Led", f, 10 + #title * 8 + 8, 10, 10, 10, LOOK.OkDim) -- TextBounds chưa có lúc dựng
	round(led)
	stroke(led, LOOK.Dark, 1)
	local status = label("Status", f, 13)
	status.TextColor3 = LOOK.Dark
	status.TextStrokeTransparency = 1
	status.TextXAlignment = Enum.TextXAlignment.Right
	status.AnchorPoint = Vector2.new(1, 0)
	status.Position = UDim2.fromOffset(rect.W - 10, 6)
	status.Size = UDim2.fromOffset(120, 18)
	return f, led, status
end

local function buildScope(parent: Instance, y: number, width: number): { Frame }
	local glass = box("Scope", parent, 10, y, width, LOOK.ScopeH, LOOK.Glass)
	glass.ClipsDescendants = true
	corner(glass, 4)
	stroke(glass, LOOK.Dark, 2)
	local segments: { Frame } = {}
	for i = 1, LOOK.ScopeSegments do
		local s = box("Seg" .. i, glass, 0, 0, 4, 2, LOOK.Wave)
		s.AnchorPoint = Vector2.new(0.5, 0.5)
		segments[i] = s
	end
	return segments
end

local function buildTop()
	local rect = LOOK.Top
	local f, led, status = deck("Breakers", "Breakers", rect)
	topLed = led
	topStatus = status
	local w = rect.W - 20
	scopes[1] = buildScope(f, 28, w)
	local mid = box("Middle", f, 10, 28 + LOOK.ScopeH + 4, w, 22, LOOK.Glass)
	corner(mid, 4)
	stroke(mid, LOOK.Dark, 2)
	scopeMessage = label("Message", mid, 13)
	scopeMessage.Size = UDim2.fromScale(1, 1)
	scopeMessage.TextXAlignment = Enum.TextXAlignment.Center
	scopeMessage.TextStrokeTransparency = 1
	scopes[2] = buildScope(f, 28 + LOOK.ScopeH + 30, w)

	local rowY = 28 + LOOK.ScopeH * 2 + 38
	local gap = (w - LOOK.Lever.X * RULES.Switches) / (RULES.Switches - 1)
	for i = 1, RULES.Switches do
		local b = Instance.new("TextButton")
		b.Name = "Lever" .. i
		b.Text = ""
		b.AutoButtonColor = false
		b.BackgroundTransparency = 1
		b.Position = UDim2.fromOffset(10 + (i - 1) * (LOOK.Lever.X + gap), rowY)
		b.Size = UDim2.fromOffset(LOOK.Lever.X, LOOK.Lever.Y)
		b.Parent = f
		local base = box("Base", b, (LOOK.Lever.X - LOOK.LeverBase) / 2, 6, LOOK.LeverBase, LOOK.LeverBase, LOOK.SteelDark)
		round(base)
		stroke(base, LOOK.Dark, 2)
		local stick = box("Stick", b, LOOK.Lever.X / 2, 6 + LOOK.LeverBase / 2, 10, 24, LOOK.Steel)
		stick.ZIndex = 2
		corner(stick, 4)
		stroke(stick, LOOK.Dark, 1)
		local lamp = box("Lamp", b, (LOOK.Lever.X - LOOK.Lamp) / 2, 6 + LOOK.LeverBase + 8, LOOK.Lamp, LOOK.Lamp, LOOK.OkDim)
		round(lamp)
		stroke(lamp, LOOK.Dark, 2)
		local n = label("Number", b, 12)
		n.Text = tostring(i)
		n.TextColor3 = LOOK.Dark
		n.TextStrokeTransparency = 1
		n.TextXAlignment = Enum.TextXAlignment.Center
		n.Position = UDim2.fromOffset(0, LOOK.Lever.Y - 18)
		n.Size = UDim2.fromOffset(LOOK.Lever.X, 16)
		passThrough(b)
		levers[i] = { button = b, stick = stick, lamp = lamp }
		b.Activated:Connect(function()
			toggle(i)
		end)
	end
end

local function buildBottom()
	local rect = LOOK.Bottom
	local f, led, status = deck("Capacitors", "Capacitors", rect)
	bottomLed = led
	bottomStatus = status
	local count = #RULES.Speeds
	local cell = (rect.W - 20) / count
	for i = 1, count do
		local color = LOOK.RingColors[i]
		local x = 10 + (i - 1) * cell
		local b = Instance.new("TextButton")
		b.Name = "Ring" .. i
		b.Text = ""
		b.AutoButtonColor = false
		b.BackgroundTransparency = 1
		b.Position = UDim2.fromOffset(x + (cell - LOOK.Ring) / 2, 30)
		b.Size = UDim2.fromOffset(LOOK.Ring, LOOK.Ring)
		b.Parent = f
		local holder = box("Holder", b, 0, 0, LOOK.Ring, LOOK.Ring, LOOK.Dark)
		holder.BackgroundTransparency = 1
		local back = box("Back", holder, 0, 0, LOOK.Ring, LOOK.Ring, LOOK.Dark)
		back.BackgroundTransparency = 1
		round(back)
		stroke(back, LOOK.Dark, LOOK.RingWidth + 6)
		local ringFrame = box("Ring", holder, 0, 0, LOOK.Ring, LOOK.Ring, color)
		ringFrame.BackgroundTransparency = 1
		round(ringFrame)
		local ringStroke = stroke(ringFrame, color, LOOK.RingWidth)
		local n = label("Number", holder, 30)
		n.Text = tostring(i)
		n.TextColor3 = LOOK.Dark
		n.TextStrokeTransparency = 1
		n.TextXAlignment = Enum.TextXAlignment.Center
		n.Size = UDim2.fromScale(1, 1)
		local notch = box("Notch", holder, 0, 0, LOOK.Notch.X, LOOK.Notch.Y, LOOK.Dark)
		notch.AnchorPoint = Vector2.new(0.5, 0.5)
		notch.ZIndex = 2
		corner(notch, 3)
		local light = box("Light", notch, 3, 3, LOOK.Notch.X - 6, LOOK.Notch.Y - 6, LOOK.Bad)
		light.ZIndex = 3
		corner(light, 2)
		local knob = box("Knob", holder, 0, 0, LOOK.Knob.X, LOOK.Knob.Y, Color3.fromRGB(21, 23, 26))
		knob.AnchorPoint = Vector2.new(0.5, 0.5)
		knob.ZIndex = 4
		corner(knob, 4)
		stroke(knob, LOOK.TextColor, 1.5)

		local meterY = 30 + LOOK.Ring + 10
		local track = box("Meter", f, x + 8, meterY, cell - 16, 12, LOOK.Glass)
		track.ClipsDescendants = true
		corner(track, 3)
		stroke(track, LOOK.Dark, 2)
		local bar = box("Fill", track, 0, 0, 0, 12, color)
		bar.Size = UDim2.fromScale(0, 1)
		local plate = label("Plate", f, 12)
		plate.TextColor3 = LOOK.Dark
		plate.TextStrokeTransparency = 1
		plate.TextXAlignment = Enum.TextXAlignment.Center
		plate.Position = UDim2.fromOffset(x + 8, meterY + 16)
		plate.Size = UDim2.fromOffset(cell - 16, 16)

		passThrough(b)
		rings[i] = {
			button = b,
			holder = holder,
			stroke = ringStroke,
			knob = knob,
			notch = notch,
			notchLight = light,
			bar = bar,
			plate = plate,
		}
		b.InputBegan:Connect(function(inputObject: InputObject)
			local t = inputObject.UserInputType
			if (t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch) and i == state.active then
				hit(os.clock())
			end
		end)
	end
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Repair", look.Size, Vector2.zero, ctx.gui)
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

	-- Nút trong suốt dưới mọi thứ: chỉ để bật Modal (thả chuột khỏi góc nhìn thứ nhất)
	catcher = Instance.new("TextButton")
	catcher.Name = "Catcher"
	catcher.Text = ""
	catcher.AutoButtonColor = false
	catcher.BackgroundTransparency = 1
	catcher.Size = UDim2.fromScale(1, 1)
	catcher.ZIndex = 0
	catcher.Parent = root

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

	buildTop()
	buildBottom()

	-- Hàng gợi ý dưới cùng
	local fy = look.Bottom.Y + look.Bottom.H + 10
	local hint = label("Hint", root, 12)
	hint.Text = "Turn every light green · Hit the lit ring when the marker meets the notch"
	hint.TextWrapped = true
	hint.Position = UDim2.fromOffset(16, fy)
	hint.Size = UDim2.fromOffset(look.Size.X - 32 - 56, 28)
	keyChip(if Util.isPhone() then "Tap" else "Space", root, UDim2.fromOffset(look.Size.X - 16 - 46, fy + 5), 46)

	-- Thông báo ngắn ngay trên mép trên panel, sống cả khi panel đã đóng
	local toastOffset = Vector2.new(look.Offset.X, look.Offset.Y - look.Size.Y * look.AnchorPoint.Y - 8)
	local toastHolder = plainFrame("RepairToast", Vector2.new(look.Size.X, 28), Vector2.zero, ctx.gui)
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

-- Sóng trên màn: biên độ theo số đèn còn tắt
local function drawScope(segments: { Frame }, now: number, amp: number, seed: number)
	local w = LOOK.Top.W - 20
	local h = LOOK.ScopeH
	local n = #segments
	local function y(k: number): number
		local wobble = math.sin(k * 0.7 + now * 6 + seed) * 0.5 + math.sin(k * 2.3 - now * 10 + seed * 3) * 0.35
		local noise = if amp > 0 then rng:NextNumber(-0.3, 0.3) else 0
		return h / 2 + (wobble + noise) * amp * h * 0.42
	end
	local prevX, prevY = 0, y(0)
	for k = 1, n do
		local x = k / n * w
		local ny = y(k)
		local dx, dy = x - prevX, ny - prevY
		local s = segments[k]
		s.Position = UDim2.fromOffset((x + prevX) / 2, (ny + prevY) / 2)
		s.Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy) + 1, 2)
		s.Rotation = math.deg(math.atan2(dy, dx))
		s.BackgroundColor3 = if amp == 0 then LOOK.Ok else LOOK.Wave
		prevX, prevY = x, ny
	end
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

	local amp = offCount() / RULES.Switches
	drawScope(scopes[1], now, amp, 1)
	drawScope(scopes[2], now, amp * 0.8, 4)

	if finishing then
		return
	end

	-- Cục chạy của vòng đang làm
	local i = state.active
	local ring = state.rings[i]
	if ring then
		ring.angle = (ring.angle + (RULES.Speeds[i] + ring.boost) * dt) % 360
		placeOnRing(rings[i].knob, ring.angle)
	end

	-- Rung vòng vừa bấm trượt
	for k, view in rings do
		local offset = 0
		if k == shakeRing and now < shakeUntil then
			offset = math.sin((shakeUntil - now) / LOOK.ShakeSeconds * math.pi * 4) * 5
		end
		view.holder.Position = UDim2.fromOffset(offset, 0)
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

function Repair.Build(ctx: Util.Context)
	build(ctx)
end

function Repair.Start(ctx: Util.Context)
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
			elseif action == "MinigameHit" then
				hit(os.clock())
			end
		end)
	end

	player:GetAttributeChangedSignal("InteractMinigame"):Connect(onMinigameChanged)
	player:GetAttributeChangedSignal("InteractId"):Connect(onMinigameChanged)

	trackHumanoid(player.Character)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Humanoid", 5)
		trackHumanoid(character)
	end)

	if LOOK.Demo then
		local command = Instance.new("TextChatCommand")
		command.Name = "RepairDemoCommand"
		command.PrimaryAlias = "/suadien"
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

function Repair.Render(dt: number, now: number)
	render(dt, now)
end

return Repair
