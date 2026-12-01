--!strict
-- Controllers/Presentation/HUD/Sanity (cụm K7 Trình bày, phía client)
-- Phần 2 · Sanity dạng ECG (góc trên phải, không khung)
--   Dải sóng là ảnh vẽ trong Figma (một nhịp 76×32, nối liền hai đầu), code cho trượt theo nhịp tim.
--   Đọc Attribute của người chơi: Sanity, MaxSanity, State (Downed/Dead), InSafeZone.
--   Màu theo mốc Config.Sanity.Tiers (≥70 xanh, 30–69 vàng, <30 đỏ + sóng loạn). Số thật hiện bằng font Special Elite.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(script.Parent.Util)

local plainFrame = Util.plainFrame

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
	Font = Font.new("rbxasset://fonts/families/SpecialElite.json"), -- font máy đánh chữ cũ, giống đồng hồ
	Number = { X = 78, Y = 2, W = 54, H = 36, Size = 30 }, -- số thật, căn phải sát dấu +
	NumberStrokeTransparency = 0.35, -- viền tối quanh số để đọc được trên nền sáng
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
	LossPop = { Seconds = 0.35, Scale = 1.4 }, -- (Thành 02/12) bị trừ sanity: số to lên rồi nhỏ lại; Scale = 1 là tắt
}

-- Sanity
type Strip = { strip: Frame, tiles: { ImageLabel } }
local waveGroup: CanvasGroup
local waveStrip: Strip
local shadowStrip: Strip
local flatline: Frame
local flatShadow: Frame
local numberText: TextLabel
local numberShadow: TextLabel
local plusLabel: TextLabel
local wavePhase = 0 -- 0–1 trong một nhịp
local currentWave = ""
local lastSanity: number? = nil
local flashColor = Color3.new(1, 1, 1)
local flashUntil = 0
local popUntil = 0 -- bị trừ sanity: số đang phồng tới mốc này

-- Số sanity: bóng đen lệch xuống dưới phải, chữ chính phía trên (font máy đánh chữ cũ, giống đồng hồ)
local function numberLabel(parent: Instance, isShadow: boolean): TextLabel
	local look = LOOK
	local n = look.Number
	local t = Instance.new("TextLabel")
	t.Name = if isShadow then "NumberShadow" else "Number"
	t.BackgroundTransparency = 1
	t.FontFace = look.Font
	t.TextSize = n.Size
	t.TextXAlignment = Enum.TextXAlignment.Right
	local offset = if isShadow then look.ShadowOffset else Vector2.zero
	t.Position = UDim2.fromOffset(n.X + offset.X, n.Y + offset.Y)
	t.Size = UDim2.fromOffset(n.W, n.H)
	if isShadow then
		t.TextColor3 = Color3.new(0, 0, 0)
		t.TextTransparency = look.ShadowTransparency
	else
		t.TextStrokeColor3 = Color3.fromRGB(20, 12, 8)
		t.TextStrokeTransparency = look.NumberStrokeTransparency
		t.ZIndex = 2
	end
	t.Parent = parent
	return t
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

	numberShadow = numberLabel(root, true)
	numberText = numberLabel(root, false)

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
			popUntil = now + look.LossPop.Seconds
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

	-- Số thật, không có số 0 ở đầu
	local text = tostring(math.clamp(math.floor(sanity + 0.5), 0, 999))
	numberText.Text = text
	numberShadow.Text = text
	numberText.TextColor3 = numberColor
	-- Bị trừ: số to lên rồi nhỏ lại (nửa vòng sin trong LossPop.Seconds)
	local popLeft = math.clamp((popUntil - now) / look.LossPop.Seconds, 0, 1)
	local popSize = math.floor(look.Number.Size * (1 + (look.LossPop.Scale - 1) * math.sin(math.pi * popLeft)) + 0.5)
	numberText.TextSize = popSize
	numberShadow.TextSize = popSize
	numberText.TextTransparency = if downed then look.DownedTransparency else 0
	numberShadow.TextTransparency = if downed then 1 else look.ShadowTransparency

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
