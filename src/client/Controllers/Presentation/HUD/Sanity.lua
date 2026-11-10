--!strict
-- Controllers/Presentation/HUD/Sanity (cụm K7 Trình bày, phía client)
-- Phần 2 · Sanity dạng ECG (góc trên phải, không khung)
--   Dải sóng là ảnh vẽ trong Figma (một nhịp 76×32, nối liền hai đầu), code cho trượt theo nhịp tim.
--   Đọc Attribute của người chơi: Sanity, MaxSanity, State (Downed/Dead), InSafeZone.
--   Màu theo mốc Config.Sanity.Tiers (≥70 xanh, 30–69 vàng, <30 đỏ + sóng loạn). Số thật hiện bằng LED 3 chữ số.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(script.Parent.Util)

local corner = Util.corner
local plainFrame = Util.plainFrame
local DIGIT_SEGMENTS = Util.DIGIT_SEGMENTS
type Segment = Util.Segment

local player = Players.LocalPlayer

local Sanity = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080 trong Figma), không phải số cân bằng game
local LOOK = {
	WaveNormal = "rbxassetid://78470620007590",
	WaveIrregular = "rbxassetid://106722409429248",
	Size = Vector2.new(146, 40),
	AnchorPoint = Vector2.new(1, 0), -- góc trên phải
	ScreenPoint = Vector2.new(1, 0),
	Offset = Vector2.new(-14, 12),
	MinScale = 0.5, -- nhỏ hơn đồng hồ nên không cho co quá 0.5, số vẫn đọc được trên điện thoại
	Scale = 1.2, -- phóng cả phần (cỡ + khoảng cách tới mép); phải bằng Scale của Teammates để hai phần thẳng mép
	Wave = { X = 0, Y = 4, W = 76, H = 32 }, -- một nhịp trong ảnh, đường nền ở y = 20
	FadeTail = 0.35, -- phần bên trái mờ dần như vệt máy theo dõi
	ShadowOffset = Vector2.new(1, 2),
	ShadowTransparency = 0.45,
	FlatlineY = 18, -- đường thẳng khi chết, khớp đường nền của sóng
	FlatlineThickness = 4,
	Digit = { W = 14, H = 24, Thickness = 3 },
	DigitX = { 84, 101, 118 },
	DigitY = 8,
	DigitStrokeTransparency = 0.25, -- viền đen quanh số để đọc được trên nền sáng
	PlusX = 134,
	PlusY = 2,
	PlusSize = 14,
	Colors = {
		High = Color3.fromRGB(63, 207, 90),
		Mid = Color3.fromRGB(242, 211, 58),
		Low = Color3.fromRGB(255, 74, 58),
		Dead = Color3.fromRGB(120, 120, 120),
	},
	Bpm = { High = 70, Mid = 100, Low = 140, Downed = 45 },
	LowJitter = 0.35, -- dưới mốc Mid: nhịp lúc nhanh lúc chậm ±35%
	DownedTransparency = 0.45,
	FlashSeconds = 0.4,
	LossFlash = Color3.fromRGB(255, 255, 255),
	GainFlash = Color3.fromRGB(170, 255, 190),
}

-- Sanity
type Strip = { strip: Frame, tiles: { ImageLabel } }
local waveGroup: CanvasGroup
local waveStrip: Strip
local shadowStrip: Strip
local flatline: Frame
local flatShadow: Frame
local sanityDigits: { { [string]: Segment } } = {}
local plusLabel: TextLabel
local wavePhase = 0 -- 0–1 trong một nhịp
local currentWave = ""
local lastSanity: number? = nil
local flashColor = Color3.new(1, 1, 1)
local flashUntil = 0

-- Một chữ số LED 7 đoạn; viền dùng làm bóng đen (sanity) thay vì ánh phát sáng
local function sevenSegment(parent: Instance, name: string, d: { W: number, H: number, Thickness: number }, position: Vector2): { [string]: Segment }
	local holder = plainFrame(name, Vector2.new(d.W, d.H), position, parent)
	local t = d.Thickness
	local half = d.H / 2
	local rects: { [string]: { number } } = {
		a = { 2, 0, d.W - 4, t },
		b = { d.W - t, 2, t, half - 3 },
		c = { d.W - t, half + 1, t, half - 3 },
		d = { 2, d.H - t, d.W - 4, t },
		e = { 0, half + 1, t, half - 3 },
		f = { 0, 2, t, half - 3 },
		g = { 2, half - t / 2, d.W - 4, t },
	}
	local segments: { [string]: Segment } = {}
	for segName, r in rects do
		local bar = plainFrame(segName, Vector2.new(r[3], r[4]), Vector2.new(r[1], r[2]), holder)
		bar.BackgroundTransparency = 0
		corner(bar, 1)
		local outline = Instance.new("UIStroke")
		outline.Color = Color3.new(0, 0, 0)
		outline.Thickness = 1.5
		outline.Transparency = LOOK.DigitStrokeTransparency
		outline.Parent = bar
		segments[segName] = { bar = bar, glow = outline }
	end
	return segments
end

-- Dải 3 ô ảnh sóng đặt liền nhau; trượt sang trái một ô rồi quay lại nên trông như chạy mãi
local function makeStrip(name: string, parent: Instance, offset: Vector2): Strip
	local w = LOOK.Wave
	local strip = plainFrame(name, Vector2.new(w.W * 3, w.H), offset, parent)
	local tiles: { ImageLabel } = {}
	for i = 1, 3 do
		local tile = Instance.new("ImageLabel")
		tile.Name = "Tile" .. i
		tile.Size = UDim2.fromOffset(w.W, w.H)
		tile.Position = UDim2.fromOffset((i - 1) * w.W, 0)
		tile.BackgroundTransparency = 1
		tile.Parent = strip
		table.insert(tiles, tile)
	end
	return { strip = strip, tiles = tiles }
end

local function build(ctx: Util.Context)
	local look = LOOK
	local root = plainFrame("Sanity", look.Size, Vector2.zero, ctx.gui)
	root.AnchorPoint = look.AnchorPoint
	root.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	local scale = Instance.new("UIScale")
	scale.Parent = root
	ctx.addScaled({ frame = root, scale = scale, screenPoint = look.ScreenPoint, offset = look.Offset, minScale = look.MinScale, size = look.Scale })

	-- Sóng: nhóm lại để làm mờ dần phần đuôi bên trái và cắt gọn trong 76×32
	local w = look.Wave
	waveGroup = Instance.new("CanvasGroup")
	waveGroup.Name = "Wave"
	waveGroup.Size = UDim2.fromOffset(w.W + look.ShadowOffset.X, w.H + look.ShadowOffset.Y)
	waveGroup.Position = UDim2.fromOffset(w.X, w.Y)
	waveGroup.BackgroundTransparency = 1
	waveGroup.Parent = root
	local fade = Instance.new("UIGradient")
	fade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(look.FadeTail, 0),
		NumberSequenceKeypoint.new(1, 0),
	})
	fade.Parent = waveGroup

	shadowStrip = makeStrip("Shadow", waveGroup, look.ShadowOffset) -- bóng đen nằm dưới
	for _, tile in shadowStrip.tiles do
		tile.ImageColor3 = Color3.new(0, 0, 0)
		tile.ImageTransparency = look.ShadowTransparency
	end
	waveStrip = makeStrip("Line", waveGroup, Vector2.zero)

	flatShadow = plainFrame("FlatShadow", Vector2.new(w.W, look.FlatlineThickness), Vector2.new(look.ShadowOffset.X, look.FlatlineY + look.ShadowOffset.Y), waveGroup)
	flatShadow.BackgroundTransparency = look.ShadowTransparency
	flatShadow.BackgroundColor3 = Color3.new(0, 0, 0)
	flatline = plainFrame("Flatline", Vector2.new(w.W, look.FlatlineThickness), Vector2.new(0, look.FlatlineY), waveGroup)
	flatline.BackgroundTransparency = 0

	for i, x in look.DigitX do
		sanityDigits[i] = sevenSegment(root, "Digit" .. i, look.Digit, Vector2.new(x, look.DigitY))
	end

	plusLabel = Instance.new("TextLabel")
	plusLabel.Name = "SafeZone"
	plusLabel.Text = "+"
	plusLabel.Font = Enum.Font.GothamBlack
	plusLabel.TextSize = look.PlusSize
	plusLabel.Size = UDim2.fromOffset(look.PlusSize, look.PlusSize)
	plusLabel.Position = UDim2.fromOffset(look.PlusX, look.PlusY)
	plusLabel.BackgroundTransparency = 1
	plusLabel.TextStrokeTransparency = 0.3
	plusLabel.TextColor3 = look.Colors.High
	plusLabel.Visible = false
	plusLabel.Parent = root
end

local function setWave(image: string)
	if currentWave == image then
		return
	end
	currentWave = image
	for _, tile in waveStrip.tiles do
		tile.Image = image
	end
	for _, tile in shadowStrip.tiles do
		tile.Image = image
	end
end

local function render(dt: number, now: number)
	local look = LOOK
	local tiers = Config.Sanity.Tiers
	local rawSanity = player:GetAttribute("Sanity")
	local rawMax = player:GetAttribute("MaxSanity")
	local sanity = if type(rawSanity) == "number" then rawSanity else (if type(rawMax) == "number" then rawMax else Config.Sanity.Max)
	local state = player:GetAttribute("State")
	local dead = state == "Dead" or sanity <= 0
	local downed = state == "Downed"
	local safe = player:GetAttribute("InSafeZone") == true

	-- Màu theo mốc số thật (không theo phần trăm), nên mọi role hiểu giống nhau
	local color = if dead
		then look.Colors.Dead
		elseif sanity >= tiers.High then look.Colors.High
		elseif sanity >= tiers.Mid then look.Colors.Mid
		else look.Colors.Low

	-- Vừa bị trừ thì số chớp trắng, vừa được cộng thì chớp xanh
	if lastSanity ~= nil and math.floor(sanity) ~= math.floor(lastSanity) then
		flashColor = if sanity < lastSanity then look.LossFlash else look.GainFlash
		flashUntil = now + look.FlashSeconds
		if sanity < lastSanity then
			wavePhase = (wavePhase + 0.5) % 1 -- sóng giật một cái
		end
	end
	lastSanity = sanity
	local numberColor = color
	if now < flashUntil then
		numberColor = flashColor:Lerp(color, 1 - (flashUntil - now) / look.FlashSeconds)
	end

	-- Sóng
	waveStrip.strip.Visible = not dead
	shadowStrip.strip.Visible = not dead
	flatline.Visible = dead
	flatShadow.Visible = dead
	flatline.BackgroundColor3 = color
	waveGroup.GroupTransparency = if downed then look.DownedTransparency else 0
	if not dead then
		local irregular = sanity < tiers.Mid
		setWave(if irregular then look.WaveIrregular else look.WaveNormal)
		local bpm = if downed
			then look.Bpm.Downed
			elseif sanity >= tiers.High then look.Bpm.High
			elseif sanity >= tiers.Mid then look.Bpm.Mid
			else look.Bpm.Low * (1 + look.LowJitter * 2 * math.noise(now * 0.7, 0.3))
		wavePhase = (wavePhase + dt * bpm / 60) % 1
		local x = -wavePhase * look.Wave.W
		waveStrip.strip.Position = UDim2.fromOffset(x, 0)
		shadowStrip.strip.Position = UDim2.fromOffset(x + look.ShadowOffset.X, look.ShadowOffset.Y)
		for _, tile in waveStrip.tiles do
			tile.ImageColor3 = color
		end
	end

	-- Số thật, 3 chữ số, không có số 0 ở đầu
	local text = string.format("%3d", math.clamp(math.floor(sanity + 0.5), 0, 999))
	for i = 1, 3 do
		local ch = string.sub(text, i, i)
		local lit = if ch == " " then "" else DIGIT_SEGMENTS[tonumber(ch) or 0]
		for segName, segment in sanityDigits[i] do
			local on = string.find(lit, segName, 1, true) ~= nil
			segment.bar.BackgroundColor3 = numberColor
			segment.bar.BackgroundTransparency = if on then (if downed then look.DownedTransparency else 0) else 1
			segment.glow.Enabled = on
		end
	end

	-- Dấu + khi đang hồi sanity trong khu an toàn
	plusLabel.Visible = safe and not dead
	plusLabel.TextTransparency = 0.5 - 0.5 * math.cos(now * 4) * 0.6
end

function Sanity.Build(ctx: Util.Context)
	build(ctx)
end

function Sanity.Render(dt: number, now: number)
	render(dt, now)
end

return Sanity
