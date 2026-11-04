--!strict
-- Controllers/Presentation/HUD (cụm K7 Trình bày, phía client)
-- HUD trong trận, thêm dần từng phần. Chỉ đọc Attribute, không tự quyết định trạng thái.
--
-- Phần 1 · Đồng hồ LED (giữa mép trên)
--   Vỏ là ảnh vẽ trong Figma (clock_frame.png 400×144, hiển thị 200×72); chữ số LED 7 đoạn do code vẽ.
--   Đọc ReplicatedStorage.NightState: Clock (phút game 0–360), Alarm (Báo động → nhấp nháy đỏ).
--   Chỉ hiện giờ:phút. Dấu hai chấm nhấp nháy mỗi giây; giờ nhảy (task xong +18 phút) thì mặt số phóng to một nhịp.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local HUD = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080 trong Figma), không phải số cân bằng game
local LOOK = {
	DesignSize = Vector2.new(1920, 1080),
	MinScale = 0.35, -- cỡ nhỏ nhất trên điện thoại
	MaxScale = 1.4,
	Clock = {
		CaseImage = "rbxassetid://130393442285866", -- "" thì vẽ tạm vỏ đen bằng code
		CaseSize = Vector2.new(200, 72),
		-- Vị trí: AnchorPoint là điểm nào của đồng hồ được ghim (0,0 góc trên trái · 0.5,0 giữa mép trên · 1,1 góc dưới phải);
		-- ScreenPoint là chỗ ghim trên màn hình tính theo tỉ lệ (0.5, 0 = giữa mép trên);
		-- Offset là khoảng xê dịch thêm, tính bằng px khung thiết kế, tự co giãn theo màn hình.
		AnchorPoint = Vector2.new(0.5, 0),
		ScreenPoint = Vector2.new(0.5, 0),
		Offset = Vector2.new(0, 12),
		Display = { X = 12, Y = 10, W = 176, H = 52 }, -- ô mặt số trong ảnh vỏ
		Digit = { W = 32, H = 44, Thickness = 5 },
		DigitX = { 0, 38, 92, 130 },
		ColonX = 78,
		ColonY = { 12, 28 },
		ColonSize = 5,
		LedWidth = 162,
		LedColor = Color3.fromRGB(255, 170, 40), -- đổi sang Color3.fromRGB(255, 170, 40) nếu muốn LED hổ phách
		AlarmColor = Color3.fromRGB(255, 38, 28),
		OffTransparency = 0.92, -- thanh tắt vẫn mờ như LED thật
		GlowThickness = 2,
		GlowTransparency = 0.65,
		AlarmBlinkPerSecond = 3,
		PulseMinMinutes = 5, -- giờ nhảy từ 5 phút trở lên thì phóng to một nhịp
		PulseScale = 1.12,
		PulseSeconds = 0.35,
	},
}

-- Vẽ digit cho đồng hồ LED. Thanh nào sáng cho từng chữ số 0–9
--   a
-- f   b
--   g
-- e   c
--   d
local DIGIT_SEGMENTS = { [0] = "abcdef", "bc", "abdeg", "abcdg", "bcfg", "acdfg", "acdefg", "abc", "abcdefg", "abcdfg" }

type Segment = { bar: Frame, glow: UIStroke }

local player = Players.LocalPlayer
local gui: ScreenGui
local scaled: { { frame: Frame, scale: UIScale, screenPoint: Vector2, offset: Vector2 } } = {}

-- Đồng hồ
local ledPulse: UIScale
local digits: { { [string]: Segment } } = {}
local colonDots: { Frame } = {}
local nightState: Instance? = nil
local lastClock: number? = nil

local function corner(parent: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function plainFrame(name: string, size: Vector2, position: Vector2, parent: Instance): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = UDim2.fromOffset(size.X, size.Y)
	f.Position = UDim2.fromOffset(position.X, position.Y)
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

-- Co giãn theo màn hình: cả kích thước lẫn khoảng cách tới mép đều nhân cùng một tỉ lệ
local function updateScale()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local view = camera.ViewportSize
	local k = math.clamp(math.min(view.X / LOOK.DesignSize.X, view.Y / LOOK.DesignSize.Y), LOOK.MinScale, LOOK.MaxScale)
	for _, item in scaled do
		item.scale.Scale = k
		item.frame.Position = UDim2.new(item.screenPoint.X, item.offset.X * k, item.screenPoint.Y, item.offset.Y * k)
	end
end

------------------------------------------------------------------------
-- Phần 1 · Đồng hồ LED
------------------------------------------------------------------------
local function buildClock()
	local look = LOOK.Clock
	local clock = plainFrame("Clock", look.CaseSize, Vector2.zero, gui)
	clock.AnchorPoint = look.AnchorPoint
	clock.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	local scale = Instance.new("UIScale")
	scale.Parent = clock
	table.insert(scaled, { frame = clock, scale = scale, screenPoint = look.ScreenPoint, offset = look.Offset })

	local case = Instance.new("ImageLabel")
	case.Name = "Case"
	case.Size = UDim2.fromScale(1, 1)
	case.BackgroundTransparency = 1
	case.Image = look.CaseImage
	case.Parent = clock

	local d = look.Digit
	local led = plainFrame(
		"LED",
		Vector2.new(look.LedWidth, d.H),
		Vector2.new(look.Display.X + (look.Display.W - look.LedWidth) / 2, look.Display.Y + (look.Display.H - d.H) / 2),
		clock
	)
	ledPulse = Instance.new("UIScale")
	ledPulse.Parent = led

	local t = d.Thickness
	local half = d.H / 2
	local segmentRects: { [string]: { number } } = {
		a = { 3, 0, d.W - 6, t },
		b = { d.W - t, 3, t, half - 4 },
		c = { d.W - t, half + 1, t, half - 4 },
		d = { 3, d.H - t, d.W - 6, t },
		e = { 0, half + 1, t, half - 4 },
		f = { 0, 3, t, half - 4 },
		g = { 3, half - t / 2, d.W - 6, t },
	}
	for i, x in look.DigitX do
		local holder = plainFrame("Digit" .. i, Vector2.new(d.W, d.H), Vector2.new(x, 0), led)
		local segments: { [string]: Segment } = {}
		for name, r in segmentRects do
			local bar = plainFrame(name, Vector2.new(r[3], r[4]), Vector2.new(r[1], r[2]), holder)
			bar.BackgroundTransparency = 0
			bar.BackgroundColor3 = look.LedColor
			corner(bar, 2)
			local glow = Instance.new("UIStroke")
			glow.Color = look.LedColor
			glow.Thickness = look.GlowThickness
			glow.Transparency = look.GlowTransparency
			glow.Parent = bar
			segments[name] = { bar = bar, glow = glow }
		end
		digits[i] = segments
	end
	for i, y in look.ColonY do
		local dot = plainFrame("Colon" .. i, Vector2.new(look.ColonSize, look.ColonSize), Vector2.new(look.ColonX, y), led)
		dot.BackgroundTransparency = 0
		dot.BackgroundColor3 = look.LedColor
		corner(dot, 1)
		table.insert(colonDots, dot)
	end
end

local function renderClock(now: number)
	local state = nightState
	if state == nil then
		return
	end
	local look = LOOK.Clock
	local clockValue = state:GetAttribute("Clock")
	local minutes = if type(clockValue) == "number" then clockValue else 0
	local alarm = state:GetAttribute("Alarm") == true

	local m = math.floor(minutes) % 1440
	local text = string.format("%02d%02d", m // 60, m % 60)
	local color = if alarm then look.AlarmColor else look.LedColor
	local blinkOff = alarm and math.floor(now * look.AlarmBlinkPerSecond) % 2 == 1

	for i = 1, 4 do
		local lit = DIGIT_SEGMENTS[tonumber(string.sub(text, i, i)) or 0]
		for name, segment in digits[i] do
			local on = string.find(lit, name, 1, true) ~= nil and not blinkOff
			segment.bar.BackgroundColor3 = color
			segment.bar.BackgroundTransparency = if on then 0 else look.OffTransparency
			segment.glow.Color = color
			segment.glow.Enabled = on
		end
	end

	local colonOn = math.floor(now) % 2 == 0 and not blinkOff
	for _, dot in colonDots do
		dot.BackgroundColor3 = color
		dot.BackgroundTransparency = if colonOn then 0 else look.OffTransparency
	end

	-- Giờ nhảy (task xong +18 phút): mặt số phóng to rồi thu về
	if lastClock ~= nil and minutes - lastClock >= look.PulseMinMinutes then
		ledPulse.Scale = look.PulseScale
		TweenService:Create(ledPulse, TweenInfo.new(look.PulseSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
	lastClock = minutes
end

------------------------------------------------------------------------

function HUD.Init(_controllers)
	-- Chỉ tạo giao diện, chưa nghe gì
	gui = Instance.new("ScreenGui")
	gui.Name = "HUD"
	gui.IgnoreGuiInset = true -- được nằm sát mép trên (giữa trên không có nút menu Roblox)
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	buildClock()
end

function HUD.Start()
	gui.Parent = player:WaitForChild("PlayerGui")
	nightState = ReplicatedStorage:WaitForChild("NightState")

	updateScale()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end

	-- Mỗi frame: dấu hai chấm và nhấp nháy Báo động cần nhịp đều, nên vẽ lại liên tục thay vì chỉ khi Attribute đổi
	RunService.RenderStepped:Connect(function()
		renderClock(os.clock())
	end)
end

return HUD
