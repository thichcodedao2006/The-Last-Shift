--!strict
-- Controllers/Presentation/MinigameUI/Rhythm (cụm K7 Trình bày, phía client)
-- Mini game Canh nhịp (tắt tủ loa ở Hội trường 12)
--   Panel kim loại gỉ giữa phía dưới màn hình, trên hàng ô vật phẩm. Bên trong:
--     dải "Đang làm" (tên task · toà — bước, [Q] Thoát) → mặt đồng hồ VU có ô xanh và kim quét
--     → chấm chuỗi trúng + tốc độ + gợi ý [Space] → thanh tiến độ, %, thời gian còn lại ước tính.
--   Luật theo tài liệu "Hệ thống task Đêm 1": tiến độ tự chạy theo thời gian nền; bấm khi kim trong ô xanh thì
--   chuỗi tăng, ô hẹp lại (30% → 10%), tốc độ tăng (×1,0 → ×2,5), ô dời chỗ; hụt thì chuỗi về 0, khoá bấm 0,4 giây,
--   không trừ tiến độ. Bước gây ồn: hiện "⚠ Bước này gây ồn" lúc vào và biểu tượng loa phát sóng cạnh panel.
--   Thoát (Q, hoặc di chuyển) thì giữ %; quái tới gần thì panel nháy đỏ rồi đóng; bị bắt thì lùi 25%.
--   Đang chơi thì tắt nhảy để Space chỉ dùng cho bấm.
--
--   Nối với server như các mini game khác (Nam 15/12): node có Kieu = "MGCN" thì server mở mini game loại MGCN
--   (Config.Task.Minigame.MinSeconds.MGCN); tiến độ chạy trên client, đủ 100% thì chờ tới InteractEnd rồi
--   Minigame.Report "Done"; thoát (Q, di chuyển) gửi "Fail", tiến độ giữ ở client cho lần sau.
--   Số luật đọc từ node (thiếu thì lấy RULES): NenGiay (giây nền), CN_RongO (độ rộng ô %, theo chuỗi),
--   CN_HeSo (hệ số tốc độ), CN_ChuKy (giây kim quét), CN_KhoaSai (giây khoá khi hụt). Node có NoiseRadius
--   hoặc On = true thì hiện cảnh báo gây ồn. Tên hiện là ActionText của node (nên viết tiếng Anh).
--   Âm: AmTrung (bấm trúng ô xanh) và AmTrat (bấm hụt) trên node là id trong AudioDefs.Sounds, phát 2D cho người chơi.
--   Node Kieu = "CanhNhip" (vd Tắt loa Đêm 1) vẫn là giữ E như cũ cho tới khi đổi Kieu.
--   Bản chơi thử (LOOK.Demo): lệnh chat
--     /mg            → mở hoặc đóng Tắt loa (18 giây)
--     /mg chi        → Thay cầu chì (40 giây)
--     /mg quai       → giả lập quái tới gần
--     /mg bat        → giả lập bị bắt (lùi 25%)
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(script.Parent.Util)
local Audio = require(script.Parent.Parent.Audio)

local corner = Util.corner
local plainFrame = Util.plainFrame
local tween = Util.tween

local player = Players.LocalPlayer

local Rhythm = {}

local KIND = "MGCN"

-- Số luật của bản chơi thử (theo tài liệu thiết kế). Khi nối server thì chuyển vào Config
local RULES = {
	ZoneWidth = { 0.30, 0.24, 0.19, 0.15, 0.12, 0.10 }, -- độ rộng ô xanh theo chuỗi 0..5+
	Speed = { 1, 1.3, 1.6, 1.9, 2.2, 2.5 }, -- hệ số tiến độ theo chuỗi
	SweepSeconds = 1.6, -- kim quét đi và về (Đêm 2: 1,3 · Đêm 3: 1,1)
	MissLockSeconds = 0.4,
	CaughtLossPercent = 25,
}

type Spec = {
	name: string,
	where: string,
	base: number,
	done: string,
	loud: boolean,
	zoneWidth: { number },
	speed: { number },
	sweep: number,
	missLock: number,
	hitSound: string?,
	missSound: string?,
}

local DEMO_TASKS: { [string]: Spec } = {
	loa = { name = "Shut down the speakers", where = "Building 12", base = 18, done = "Speakers off", loud = true,
		zoneWidth = RULES.ZoneWidth, speed = RULES.Speed, sweep = RULES.SweepSeconds, missLock = RULES.MissLockSeconds },
	chi = { name = "Replace the fuse", where = "Building 24", base = 40, done = "Fuse replaced", loud = false,
		zoneWidth = RULES.ZoneWidth, speed = RULES.Speed, sweep = RULES.SweepSeconds, missLock = RULES.MissLockSeconds },
}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080 trong Figma), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://114299523516842", -- canhnhip_mg_panel 1120×300 (đã có texture gỉ)
	MeterImage = "rbxassetid://124074979697157", -- mặt đồng hồ VU + kính 1060×92
	NeedleImage = "rbxassetid://78877263816955", -- kim trắng 16×100
	GlowImage = "rbxassetid://120591134697688", -- quầng sáng kim 64×120
	SpeakerImage = "rbxassetid://114047866434264", -- loa 68×68
	Wave1Image = "rbxassetid://81919410055431",
	Wave2Image = "rbxassetid://109116706955606",
	-- Ghim giữa mép dưới panel vào giữa mép dưới màn hình, nằm trên hàng ô vật phẩm
	AnchorPoint = Vector2.new(0.5, 1),
	ScreenPoint = Vector2.new(0.5, 1),
	Offset = Vector2.new(0, -110),
	MinScale = 0.5,
	Scale = 1.66, -- bằng các mini game khác (Shelf, Count, Papers): chữ 14 px thiết kế đọc được
	Size = Vector2.new(560, 150),
	Meter = { X = 15, Y = 35, W = 530, H = 46 },
	Needle = Vector2.new(8, 50),
	Glow = Vector2.new(32, 60),
	NeedleColor = Color3.fromRGB(255, 170, 40),
	LockedColor = Color3.fromRGB(110, 110, 110),
	GlowTransparency = 0.45,
	ZoneColor = Color3.fromRGB(63, 207, 90),
	HitColor = Color3.fromRGB(120, 255, 150),
	MissColor = Color3.fromRGB(255, 74, 58),
	TextColor = Color3.fromRGB(241, 241, 238),
	Muted = 0.4, -- độ trong chữ phụ
	Font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	KeyFont = Enum.Font.GothamBold,
	TextSize = 14,
	NoiseIcon = { X = 570, Y = 8, Size = 34, WaveSeconds = 1.2 },
	WarnSeconds = 2,
	ToastSeconds = 1.6,
	Demo = true,
}

local root: Frame
local scale: UIScale -- scale thật = fitScale × pop (xem Lockpick)
local fitScale: UIScale -- addScaled ghi vào đây; render không được ghi đè
local doing: TextLabel
local meter: ImageButton
local meterFlash: UIStroke
local zone: Frame
local needleLayer: Frame
local needle: ImageLabel
local glow: ImageLabel
local pips: { Frame } = {}
local mul: TextLabel
local mulScale: UIScale
local barFill: Frame
local pct: TextLabel
local eta: TextLabel
local warn: TextLabel
local toast: TextLabel
local noise: Frame
local waves: { { img: ImageLabel, scale: UIScale } } = {}
local cardStroke: UIStroke

-- Trạng thái ván
local current: Spec = DEMO_TASKS.loa
local open = false
local demo = true
local currentId = ""
local finishing = false
local kept: { [string]: number } = {} -- tiến độ giữ lại theo InteractId khi thoát
local controllers: { [string]: any } = {}
local progress = 0
local streak = 0
local zoneLeft = 0.35
local lockUntil = 0
local phaseStart = 0
local needlePos = 0
local warnUntil = 0
local toastUntil = 0
local closing = false
local rng = Random.new()
local humanoid: Humanoid? = nil

local function label(name: string, parent: Instance, size: number?, bold: boolean?): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.FontFace = LOOK.Font
	t.TextSize = math.max(size or LOOK.TextSize, 14)
	t.TextColor3 = LOOK.TextColor
	t.TextStrokeTransparency = 0.6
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
	img.Size = UDim2.fromOffset(size.X, size.Y)
	img.Parent = parent
	return img
end

local function level(): number
	return math.min(streak, #current.speed - 1) + 1 -- chỉ số mảng Lua bắt đầu từ 1
end

local function decimal(n: number): string
	return string.format("%.1f", n)
end

local function placeZone()
	local w = current.zoneWidth[level()]
	zoneLeft = rng:NextNumber() * (1 - w)
	tween(zone, 0.18, { Position = UDim2.fromScale(zoneLeft, 0), Size = UDim2.fromScale(w, 1) })
end

local function showToast(text: string, color: Color3?, now: number)
	toast.Text = text
	toast.TextColor3 = color or LOOK.TextColor
	toastUntil = now + LOOK.ToastSeconds
end

local function flashMeter(color: Color3)
	meterFlash.Color = color
	meterFlash.Transparency = 0
	tween(meterFlash, 0.25, { Transparency = 1 })
end

local function renderStats()
	local lv = level()
	for i, pip in pips do
		local on = i <= streak
		pip.BackgroundColor3 = if streak >= 5 then Color3.fromRGB(255, 210, 122) elseif on then LOOK.NeedleColor else Color3.new(1, 1, 1)
		pip.BackgroundTransparency = if on then 0 else 0.88
	end
	mul.Text = "×" .. decimal(current.speed[lv])
	barFill.Size = UDim2.fromScale(progress / 100, 1)
	pct.Text = string.format("%d%%", math.floor(progress))
	local left = (100 - progress) / (100 / current.base * current.speed[lv])
	eta.Text = if progress >= 100 then "done" else string.format("~%ds", math.ceil(left))
end

local function setJump(enabled: boolean)
	local h = humanoid
	if h then
		h:SetStateEnabled(Enum.HumanoidStateType.Jumping, enabled)
	end
end

local function close(message: string?, color: Color3?, now: number)
	if not open then
		return
	end
	open = false
	setJump(true)
	root.Visible = false
	if message then
		showToast(message, color, now)
	end
end

local function openGame(spec: Spec, now: number)
	if open then
		return
	end
	if spec ~= current then
		progress = 0
	end
	current = spec
	if progress >= 100 then
		progress = 0
	end
	open = true
	closing = false
	streak = 0
	lockUntil = 0
	phaseStart = now
	doing.Text = string.format('<b>%s</b><font transparency="%.2f"> · %s</font>', current.name, LOOK.Muted, current.where)
	noise.Visible = current.loud
	warnUntil = if current.loud then now + LOOK.WarnSeconds else 0
	placeZone()
	renderStats()
	root.Visible = true
	scale.Scale = fitScale.Scale * 0.96
	setJump(false)
end

local lastSound: Audio.Handle? = nil

-- Âm trúng/trật: file dài hơn nhịp bấm thì cắt đuôi âm trước cho khỏi chồng lên nhau
local function playPress(id: string?)
	if id == nil then
		return
	end
	local previous = lastSound
	if previous then
		previous:Stop(0.08)
	end
	lastSound = Audio.Play2D(id)
end

local function hit(now: number)
	if not open or closing or progress >= 100 or now < lockUntil then
		return
	end
	local w = current.zoneWidth[level()]
	if needlePos >= zoneLeft and needlePos <= zoneLeft + w then
		streak += 1
		flashMeter(LOOK.HitColor)
		playPress(current.hitSound)
		zone.BackgroundTransparency = 0.1
		tween(zone, 0.22, { BackgroundTransparency = 0.45 })
		mulScale.Scale = 1.35
		tween(mulScale, 0.25, { Scale = 1 }, 0, Enum.EasingStyle.Back)
	else
		streak = 0
		lockUntil = now + current.missLock
		flashMeter(LOOK.MissColor)
		playPress(current.missSound)
		-- rung ngang
		local base = UDim2.fromOffset(LOOK.Meter.X, LOOK.Meter.Y)
		meter.Position = base + UDim2.fromOffset(-5, 0)
		tween(meter, 0.25, { Position = base }, 0, Enum.EasingStyle.Elastic)
	end
	placeZone()
	renderStats()
end

local function monsterNear(now: number)
	if not open or closing then
		return
	end
	closing = true
	cardStroke.Color = LOOK.MissColor
	cardStroke.Transparency = 0
	tween(cardStroke, 0.25, { Transparency = 1 }, 0, Enum.EasingStyle.Sine)
	showToast("Something is coming...", Color3.fromRGB(255, 138, 122), now)
	task.delay(1, function()
		close(string.format("Interrupted · kept %d%%", math.floor(progress)), Color3.fromRGB(255, 138, 122), os.clock())
	end)
end

local function caught(now: number)
	local before = progress
	progress = math.max(0, progress - RULES.CaughtLossPercent)
	renderStats()
	close(string.format("Caught · progress %d%% → %d%%", math.floor(before), math.floor(progress)), Color3.fromRGB(255, 138, 122), now)
end

-- Nối server ---------------------------------------------------------------------------------------

local function report(id: string, result: "Done" | "Fail")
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

-- "30,24,19" → { 0.30, 0.24, 0.19 } (chia 100 khi là phần trăm)
local function numberList(value: unknown, percent: boolean): { number }?
	if typeof(value) ~= "string" then
		return nil
	end
	local list: { number } = {}
	for piece in string.gmatch(value, "[^,]+") do
		local n = tonumber(piece)
		if n == nil then
			return nil
		end
		table.insert(list, if percent then n / 100 else n)
	end
	return if #list > 0 then list else nil
end

local function positive(node: Instance, name: string): number?
	local v = node:GetAttribute(name)
	return if typeof(v) == "number" and v > 0 then v else nil
end

local function specOf(node: Instance?): Spec
	local name = "Keep the rhythm"
	local where = ""
	local base = 20
	local loud = false
	local zoneWidth, speed = RULES.ZoneWidth, RULES.Speed
	local sweep, missLock = RULES.SweepSeconds, RULES.MissLockSeconds
	local hitSound: string?, missSound: string? = nil, nil
	if node then
		local action = node:GetAttribute("ActionText")
		if typeof(action) == "string" and action ~= "" then
			name = action
		end
		local code = node:GetAttribute("Building")
		if typeof(code) == "string" then
			where = "Building " .. code
		end
		base = positive(node, "NenGiay") or base
		loud = positive(node, "NoiseRadius") ~= nil or node:GetAttribute("On") == true
		zoneWidth = numberList(node:GetAttribute("CN_RongO"), true) or zoneWidth
		speed = numberList(node:GetAttribute("CN_HeSo"), false) or speed
		sweep = positive(node, "CN_ChuKy") or sweep
		missLock = positive(node, "CN_KhoaSai") or missLock
		local h, m = node:GetAttribute("AmTrung"), node:GetAttribute("AmTrat")
		hitSound = if typeof(h) == "string" and h ~= "" then h else nil
		missSound = if typeof(m) == "string" and m ~= "" then m else nil
	end
	-- hai bảng phải cùng độ dài để chỉ số chuỗi dùng chung
	local n = math.min(#zoneWidth, #speed)
	return {
		name = name,
		where = where,
		base = base,
		done = "Done",
		loud = loud,
		zoneWidth = table.move(zoneWidth, 1, n, 1, {}),
		speed = table.move(speed, 1, n, 1, {}),
		sweep = sweep,
		missLock = missLock,
		hitSound = hitSound,
		missSound = missSound,
	}
end

local function quit(now: number)
	if not open or closing then
		return
	end
	if not demo then
		kept[currentId] = progress
		report(currentId, "Fail")
	end
	close(string.format("Exited · kept %d%%", math.floor(progress)), nil, now)
end

local function finish(now: number)
	closing = true
	showToast(current.done, Color3.fromRGB(157, 255, 180), now)
	local id = currentId
	if demo then
		task.delay(0.9, function()
			close(nil, nil, os.clock())
		end)
		return
	end
	kept[id] = nil
	local finishAt = player:GetAttribute("InteractEnd")
	local wait = if typeof(finishAt) == "number" then finishAt - workspace:GetServerTimeNow() else 0
	task.delay(math.max(wait, 0) + Config.Interaction.MinigameSendDelay, function()
		if player:GetAttribute("InteractId") == id then
			report(id, "Done")
		end
	end)
	task.delay(math.max(wait, 0) + 0.9, function()
		if open and currentId == id then
			close(nil, nil, os.clock())
		end
	end)
end

local function openTask(id: string, now: number)
	local spec = specOf(nodeOf(id))
	demo = false
	currentId = id
	current = spec
	progress = kept[id] or 0
	openGame(spec, now)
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
		openTask(id, now)
	elseif open and not demo then
		if closing then
			close(nil, nil, now)
		else
			kept[currentId] = progress
			close(string.format("Interrupted · kept %d%%", math.floor(progress)), Color3.fromRGB(255, 138, 122), now)
		end
	end
end

local function build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Rhythm", look.Size, Vector2.zero, ctx.gui)
	root.AnchorPoint = look.AnchorPoint
	root.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	root.Visible = false
	scale = Instance.new("UIScale")
	scale.Parent = root
	fitScale = Instance.new("UIScale")
	ctx.addScaled({ frame = root, scale = fitScale, screenPoint = look.ScreenPoint, offset = look.Offset, minScale = look.MinScale, size = look.Scale })

	local panel = image("Panel", look.PanelImage, root, look.Size)
	cardStroke = Instance.new("UIStroke")
	cardStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	cardStroke.Thickness = 2
	cardStroke.Transparency = 1
	cardStroke.Parent = panel
	corner(panel, 12)

	-- Dải "Đang làm" + [Q] Thoát
	doing = label("Doing", root)
	doing.TextXAlignment = Enum.TextXAlignment.Left
	doing.Position = UDim2.fromOffset(16, 8)
	doing.Size = UDim2.fromOffset(440, 22)
	local exitText = label("ExitText", root, 12)
	exitText.Text = "Exit"
	exitText.TextTransparency = look.Muted
	exitText.TextXAlignment = Enum.TextXAlignment.Right
	exitText.AnchorPoint = Vector2.new(1, 0)
	exitText.Position = UDim2.fromOffset(look.Size.X - 16, 10)
	exitText.Size = UDim2.fromOffset(40, 18)
	keyChip("Q", root, UDim2.fromOffset(look.Size.X - 16 - 40 - 24, 10), 20)
	Util.touchExit(ctx, root, look.Size.X)

	-- Mặt đồng hồ (bấm chuột vào cũng tính là bấm)
	local m = look.Meter
	meter = Instance.new("ImageButton")
	meter.Name = "Meter"
	meter.Image = look.MeterImage
	meter.AutoButtonColor = false
	meter.BackgroundTransparency = 1
	meter.Position = UDim2.fromOffset(m.X, m.Y)
	meter.Size = UDim2.fromOffset(m.W, m.H)
	meter.ClipsDescendants = true
	meter.Parent = root
	meterFlash = Instance.new("UIStroke")
	meterFlash.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	meterFlash.Thickness = 2
	meterFlash.Transparency = 1
	meterFlash.Parent = meter
	corner(meter, 8)

	zone = Instance.new("Frame")
	zone.Name = "Zone"
	zone.BorderSizePixel = 0
	zone.BackgroundColor3 = look.ZoneColor
	zone.BackgroundTransparency = 0.45
	zone.Size = UDim2.fromScale(0.3, 1)
	zone.Parent = meter
	local zoneShade = Instance.new("UIGradient")
	zoneShade.Rotation = 90
	zoneShade.Transparency = NumberSequence.new(0, 0.35)
	zoneShade.Parent = zone
	local zoneEdge = Instance.new("UIStroke")
	zoneEdge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	zoneEdge.Color = Color3.fromRGB(120, 255, 150)
	zoneEdge.Transparency = 0.5
	zoneEdge.Parent = zone

	-- Kim và quầng sáng nằm ngoài vùng cắt để nhô nhẹ khỏi mép đồng hồ
	needleLayer = plainFrame("NeedleLayer", Vector2.new(m.W, m.H), Vector2.new(m.X, m.Y), root)
	needleLayer.ZIndex = 2
	glow = image("Glow", look.GlowImage, needleLayer, look.Glow)
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.ImageColor3 = look.NeedleColor
	glow.ImageTransparency = look.GlowTransparency
	needle = image("Needle", look.NeedleImage, needleLayer, look.Needle)
	needle.AnchorPoint = Vector2.new(0.5, 0.5)
	needle.ImageColor3 = look.NeedleColor

	-- Chấm chuỗi trúng, tốc độ, gợi ý phím
	for i = 1, 5 do
		local pip = plainFrame("Pip" .. i, Vector2.new(10, 10), Vector2.new(16 + (i - 1) * 15, 91), root)
		pip.BackgroundTransparency = 0.88
		pip.BackgroundColor3 = Color3.new(1, 1, 1)
		corner(pip, 5)
		pips[i] = pip
	end
	mul = label("Speed", root)
	mul.TextXAlignment = Enum.TextXAlignment.Left
	mul.Position = UDim2.fromOffset(98, 86)
	mul.Size = UDim2.fromOffset(60, 20)
	mulScale = Instance.new("UIScale")
	mulScale.Parent = mul
	local pressText = label("PressText", root, 12)
	pressText.Text = "Hit"
	pressText.TextTransparency = look.Muted
	pressText.TextXAlignment = Enum.TextXAlignment.Right
	pressText.AnchorPoint = Vector2.new(1, 0)
	pressText.Position = UDim2.fromOffset(look.Size.X - 16, 88)
	pressText.Size = UDim2.fromOffset(32, 18)
	keyChip(if Util.isPhone() then "Tap" else "Space", root, UDim2.fromOffset(look.Size.X - 16 - 32 - 52, 88), 46)

	-- Thanh tiến độ + % + thời gian còn lại
	local bar = plainFrame("Bar", Vector2.new(424, 8), Vector2.new(16, 120), root)
	bar.BackgroundTransparency = 0.88
	bar.BackgroundColor3 = Color3.new(1, 1, 1)
	corner(bar, 4)
	barFill = plainFrame("Fill", Vector2.new(0, 8), Vector2.zero, bar)
	barFill.BackgroundTransparency = 0
	barFill.BackgroundColor3 = Color3.fromRGB(230, 228, 220)
	corner(barFill, 4)
	pct = label("Percent", root)
	pct.TextXAlignment = Enum.TextXAlignment.Right
	pct.Position = UDim2.fromOffset(446, 113)
	pct.Size = UDim2.fromOffset(40, 20)
	eta = label("Eta", root, 12)
	eta.TextTransparency = look.Muted
	eta.TextXAlignment = Enum.TextXAlignment.Right
	eta.Position = UDim2.fromOffset(486, 114)
	eta.Size = UDim2.fromOffset(58, 20)

	-- Cảnh báo bước gây ồn và thông báo ngắn phía trên panel
	warn = label("Warn", root, 13)
	warn.Text = "⚠ This step is loud"
	warn.TextTransparency = 1
	warn.TextColor3 = look.NeedleColor
	warn.TextXAlignment = Enum.TextXAlignment.Left
	warn.Position = UDim2.fromOffset(2, -24)
	warn.Size = UDim2.fromOffset(300, 20)
	toast = label("Toast", ctx.gui, 18)
	toast.AnchorPoint = Vector2.new(0.5, 1)
	toast.Position = UDim2.new(0.5, 0, 1, -330)
	toast.Size = UDim2.fromOffset(600, 28)
	toast.TextTransparency = 1
	toast.TextStrokeTransparency = 1

	-- Loa phát sóng cạnh phải panel
	local n = look.NoiseIcon
	noise = plainFrame("Noise", Vector2.new(n.Size, n.Size), Vector2.new(n.X, n.Y), root)
	image("Speaker", look.SpeakerImage, noise, Vector2.new(n.Size, n.Size))
	for _, id in { look.Wave1Image, look.Wave2Image } do
		local w = image("Wave", id, noise, Vector2.new(n.Size, n.Size))
		local s = Instance.new("UIScale")
		s.Parent = w
		table.insert(waves, { img = w, scale = s })
	end
end

local function render(dt: number, now: number)
	-- Thông báo ngắn sống cả khi panel đã đóng
	local toastOn = now < toastUntil
	toast.TextTransparency = Util.approach(toast.TextTransparency, if toastOn then 0 else 1, 10, dt)
	toast.TextStrokeTransparency = 0.6 + 0.4 * toast.TextTransparency

	if not open then
		return
	end
	scale.Scale = Util.approach(scale.Scale, fitScale.Scale, 14, dt)

	-- Di chuyển thì thoát (giữ %)
	local h = humanoid
	if h and h.MoveDirection.Magnitude > 0.1 and not closing then
		quit(now)
		return
	end

	-- Kim quét đi và về
	local phase = ((now - phaseStart) % current.sweep) / current.sweep
	needlePos = if phase < 0.5 then phase * 2 else (1 - phase) * 2
	needle.Position = UDim2.fromScale(needlePos, 0.5)
	glow.Position = needle.Position
	local locked = now < lockUntil
	needle.ImageColor3 = if locked then LOOK.LockedColor else LOOK.NeedleColor
	glow.Visible = not locked

	-- Tiến độ tự chạy
	if progress < 100 and not closing then
		progress = math.min(100, progress + dt * (100 / current.base) * current.speed[level()])
		renderStats()
		if progress >= 100 then
			finish(now)
		end
	end

	warn.TextTransparency = Util.approach(warn.TextTransparency, if now < warnUntil then 0 else 1, 8, dt)

	-- Sóng loa lan ra lần lượt
	if noise.Visible then
		for i, w in waves do
			local t = ((now / LOOK.NoiseIcon.WaveSeconds) + (i - 1) * 0.35) % 1
			w.img.ImageTransparency = 0.1 + 0.9 * t
			w.scale.Scale = 0.85 + 0.3 * t
		end
	end
end

local function trackHumanoid(character: Model?)
	humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
end

function Rhythm.Build(ctx: Util.Context)
	build(ctx)
end

function Rhythm.Start(ctx: Util.Context)
	controllers = ctx.controllers
	local minigame = controllers.Minigame
	if minigame and minigame.Claim then
		minigame.Claim(KIND)
	end
	player:GetAttributeChangedSignal("InteractMinigame"):Connect(onMinigameChanged)
	player:GetAttributeChangedSignal("InteractId"):Connect(onMinigameChanged)

	local input = ctx.controllers.Input
	if input then
		input.Pressed:Connect(function(action: string)
			local now = os.clock()
			if action == "MinigameHit" then
				hit(now)
			elseif action == "MinigameExit" and open then
				quit(now)
			end
		end)
	end
	meter.Activated:Connect(function()
		hit(os.clock())
	end)

	trackHumanoid(player.Character)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Humanoid", 5)
		trackHumanoid(character)
	end)

	if LOOK.Demo then
		local command = Instance.new("TextChatCommand")
		command.Name = "RhythmDemoCommand"
		command.PrimaryAlias = "/mg"
		command.Triggered:Connect(function(_source: TextSource, text: string)
			local arg = string.lower(string.match(text, "^%S+%s+(%S+)") or "")
			local now = os.clock()
			if arg == "quai" then
				monsterNear(now)
			elseif arg == "bat" then
				caught(now)
			elseif arg == "chi" then
				close(nil, nil, now)
				demo = true
				openGame(DEMO_TASKS.chi, now)
			elseif open then
				quit(now)
			else
				demo = true
				openGame(DEMO_TASKS.loa, now)
			end
		end)
		command.Parent = TextChatService
	end
end

function Rhythm.Render(dt: number, now: number)
	render(dt, now)
end

return Rhythm
