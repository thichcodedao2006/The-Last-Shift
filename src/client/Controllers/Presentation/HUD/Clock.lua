--!strict
-- Controllers/Presentation/HUD/Clock (cụm K7 Trình bày, phía client)
-- Phần 1 · Đồng hồ (giữa mép trên)
--   Chỉ có chữ số, không khung: giờ:phút bằng font máy đánh chữ cũ Special Elite, màu trắng ngà như mực trên giấy
--   cũ, viền tối mảnh + bóng đổ để đọc được cả ở chỗ sáng. Hợp với sổ giao ca kiểu giấy cũ.
--   Đọc ReplicatedStorage.NightState: Clock (phút game 0–360), Alarm (Báo động → chữ đỏ, nhấp nháy).
--   Dấu hai chấm nhấp nháy mỗi giây; giờ nhảy (task xong +18 phút) thì cả mặt số phóng to một nhịp.
--   Mình đang gục (State = Downed, Thành 02/12): ngay dưới đồng hồ hiện đếm ngược tới lúc hết gục (DownedUntil,
--   giờ server), chữ đỏ cùng font. Dưới số có 2 dòng giải thích (góp ý 11/12 #33): tự đứng dậy khi hết giờ,
--   đồng đội giữ E để cứu sớm, nằm càng lâu càng mất sanity (KnockdownService).
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Util = require(script.Parent.Util)

local plainFrame = Util.plainFrame

local Clock = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080 trong Figma), không phải số cân bằng game
local LOOK = {
	-- Vị trí: AnchorPoint là điểm nào của đồng hồ được ghim (0,0 góc trên trái · 0.5,0 giữa mép trên · 1,1 góc dưới phải);
	-- ScreenPoint là chỗ ghim trên màn hình tính theo tỉ lệ (0.5, 0 = giữa mép trên);
	-- Offset là khoảng xê dịch thêm, tính bằng px khung thiết kế, tự co giãn theo màn hình.
	AnchorPoint = Vector2.new(0.5, 0),
	ScreenPoint = Vector2.new(0.5, 0),
	Offset = Vector2.new(0, 10),
	Size = Vector2.new(200, 60),
	ColonWidth = 22, -- ô dấu hai chấm ở giữa; giờ căn phải về phía nó, phút căn trái
	Font = Font.new("rbxasset://fonts/families/SpecialElite.json"),
	TextSize = 50,
	Color = Color3.fromRGB(232, 223, 200), -- trắng ngà
	AlarmColor = Color3.fromRGB(214, 40, 30),
	Stroke = Color3.fromRGB(20, 12, 8),
	StrokeTransparency = 0.35,
	ShadowOffset = Vector2.new(2, 3),
	ShadowTransparency = 0.45,
	ColonOffTransparency = 0.85, -- dấu hai chấm lúc tắt vẫn mờ mờ
	AlarmBlinkPerSecond = 3,
	PulseMinMinutes = 5, -- giờ nhảy từ 5 phút trở lên thì phóng to một nhịp
	PulseScale = 1.12,
	PulseSeconds = 0.35,
	Downed = { Y = 54, Height = 44, TextSize = 38, Color = Color3.fromRGB(214, 40, 30) }, -- đếm ngược khi gục, dưới đồng hồ
	DownedHint = { Y = 98, Width = 460, LineHeight = 22, TextSize = 18 }, -- chữ giải thích dưới đếm ngược
}

type Part = { main: TextLabel, shadow: TextLabel }

local pulse: UIScale
local hours: Part
local colon: Part
local minutes: Part
local nightState: Instance? = nil
local lastClock: number? = nil
local downed: Part
local downedFrame: Frame
local downedHint: Frame
local player = Players.LocalPlayer

-- Một ô chữ: bóng đen lệch xuống dưới phải, chữ chính phía trên
local function part(parent: Instance, name: string, x: number, width: number, align: Enum.TextXAlignment): Part
	local look = LOOK
	local function label(isShadow: boolean): TextLabel
		local t = Instance.new("TextLabel")
		t.Name = if isShadow then name .. "Shadow" else name
		t.BackgroundTransparency = 1
		t.FontFace = look.Font
		t.TextSize = look.TextSize
		t.TextXAlignment = align
		t.Size = UDim2.fromOffset(width, look.Size.Y)
		local offset = if isShadow then look.ShadowOffset else Vector2.zero
		t.Position = UDim2.fromOffset(x + offset.X, offset.Y)
		if isShadow then
			t.TextColor3 = Color3.new(0, 0, 0)
			t.TextTransparency = look.ShadowTransparency
			t.TextStrokeTransparency = 1
		else
			t.TextColor3 = look.Color
			t.TextStrokeColor3 = look.Stroke
			t.TextStrokeTransparency = look.StrokeTransparency
			t.ZIndex = 2
		end
		t.Parent = parent
		return t
	end
	return { shadow = label(true), main = label(false) }
end

local function setText(p: Part, text: string)
	p.main.Text = text
	p.shadow.Text = text
end

local function build(ctx: Util.Context)
	local look = LOOK
	local clock = plainFrame("Clock", look.Size, Vector2.zero, ctx.gui)
	clock.AnchorPoint = look.AnchorPoint
	clock.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	local scale = Instance.new("UIScale")
	scale.Parent = clock
	ctx.addScaled({ frame = clock, scale = scale, screenPoint = look.ScreenPoint, offset = look.Offset, minScale = Util.MinScale })

	local face = plainFrame("Face", look.Size, Vector2.zero, clock)
	pulse = Instance.new("UIScale")
	pulse.Parent = face

	local half = (look.Size.X - look.ColonWidth) / 2
	hours = part(face, "Hours", 0, half, Enum.TextXAlignment.Right)
	colon = part(face, "Colon", half, look.ColonWidth, Enum.TextXAlignment.Center)
	minutes = part(face, "Minutes", half + look.ColonWidth, half, Enum.TextXAlignment.Left)
	setText(colon, ":")

	-- Đếm ngược khi gục: một ô chữ rộng bằng đồng hồ, ngay dưới
	local d = look.Downed
	downedFrame = plainFrame("Downed", Vector2.new(look.Size.X, d.Height), Vector2.new(0, d.Y), clock)
	downedFrame.Visible = false
	downed = part(downedFrame, "DownedTimer", 0, look.Size.X, Enum.TextXAlignment.Center)
	for _, t in { downed.main, downed.shadow } do
		t.TextSize = d.TextSize
		t.Size = UDim2.fromOffset(look.Size.X, d.Height)
	end
	downed.main.TextColor3 = d.Color

	-- Giải thích ngay dưới số: rộng hơn đồng hồ, căn giữa
	local h = look.DownedHint
	downedHint = plainFrame("DownedHint", Vector2.new(h.Width, h.LineHeight * 2), Vector2.new((look.Size.X - h.Width) / 2, h.Y), clock)
	downedHint.Visible = false
	for i, line in {
		"You're down. You'll get back up when the timer ends.",
		"A teammate can hold E on you to revive you sooner.",
	} do
		local t = Instance.new("TextLabel")
		t.Name = "Line" .. i
		t.BackgroundTransparency = 1
		t.FontFace = look.Font
		t.TextSize = h.TextSize
		t.TextColor3 = look.Color
		t.TextStrokeColor3 = look.Stroke
		t.TextStrokeTransparency = look.StrokeTransparency
		t.Text = line
		t.Size = UDim2.fromOffset(h.Width, h.LineHeight)
		t.Position = UDim2.fromOffset(0, (i - 1) * h.LineHeight)
		t.Parent = downedHint
	end
end

local function renderDowned()
	local isDowned = player:GetAttribute("State") == "Downed"
	local untilTime = player:GetAttribute("DownedUntil")
	if not isDowned or type(untilTime) ~= "number" then
		downedFrame.Visible = false
		downedHint.Visible = false
		return
	end
	local left = math.max(0, math.ceil(untilTime - workspace:GetServerTimeNow()))
	downedFrame.Visible = true
	downedHint.Visible = true
	setText(downed, string.format("%02d:%02d", left // 60, left % 60))
end

local function render(now: number)
	renderDowned()
	local state = nightState
	if state == nil then
		return
	end
	local look = LOOK
	local clockValue = state:GetAttribute("Clock")
	local value = if type(clockValue) == "number" then clockValue else 0
	local alarm = state:GetAttribute("Alarm") == true

	local m = math.floor(value) % 1440
	setText(hours, string.format("%02d", m // 60))
	setText(minutes, string.format("%02d", m % 60))

	local color = if alarm then look.AlarmColor else look.Color
	local blinkOff = alarm and math.floor(now * look.AlarmBlinkPerSecond) % 2 == 1
	local digitsTransparency = if blinkOff then 0.6 else 0
	for _, p in { hours, minutes } do
		p.main.TextColor3 = color
		p.main.TextTransparency = digitsTransparency
	end
	local colonOn = math.floor(now) % 2 == 0 and not blinkOff
	colon.main.TextColor3 = color
	colon.main.TextTransparency = if colonOn then 0 else look.ColonOffTransparency
	colon.shadow.TextTransparency = if colonOn then look.ShadowTransparency else 1

	-- Giờ nhảy (task xong +18 phút): mặt số phóng to rồi thu về
	if lastClock ~= nil and value - lastClock >= look.PulseMinMinutes then
		pulse.Scale = look.PulseScale
		TweenService:Create(pulse, TweenInfo.new(look.PulseSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	lastClock = value
end

function Clock.Build(ctx: Util.Context)
	build(ctx)
end

function Clock.Start(ctx: Util.Context)
	nightState = ctx.nightState
end

function Clock.Render(_dt: number, now: number)
	render(now)
end

return Clock
