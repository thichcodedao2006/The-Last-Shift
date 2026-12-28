--!strict
-- Controllers/Presentation/SanityVignette (cụm K7 Trình bày, phía client)
-- Viền đỏ mờ quanh màn hình, cảnh báo sanity đang ở mức đỏ (dưới Config.Sanity.Tiers.Mid, cùng mốc số sanity đỏ trên HUD).
--   Chỉ đọc Attribute của người chơi: Sanity, State. Hiện dần khi xuống mức đỏ, càng thấp càng rõ, tắt dần khi hồi lên.
--   Vẽ bằng 4 dải gradient ở 4 mép (không cần ảnh); nằm dưới HUD và mọi bảng nên không che chữ.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local player = Players.LocalPlayer

local SanityVignette = {}

-- Thông số hình ảnh, không phải số cân bằng game
local LOOK = {
	DisplayOrder = -5, -- dưới Crosshair (-1) và HUD (0)
	Color = Color3.fromRGB(170, 12, 8),
	Thickness = 0.12, -- bề dày mỗi dải, theo cạnh ngắn của màn hình
	OpacityStart = 0.35, -- độ đậm ở mép khi vừa xuống mức đỏ
	OpacityEnd = 0.47, -- độ đậm ở mép khi sanity gần 0
	PulseSeconds = 5, -- một lần chớp tắt: rõ nhất, tắt dần, rồi rõ lại
	PulseAmount = 1, -- 1 = tắt hẳn ở giữa nhịp; 0 = không chớp
	FadeSpeed = 2.5, -- hiện và tắt dần trong khoảng 1 giây
	HiddenBelow = 0.005, -- mờ hơn mức này thì tắt hẳn
}

local gui: ScreenGui
local bands: { Frame } = {}
local opacity = 0
local pulseTime = 0 -- giây từ lúc viền hiện, để lần nào cũng bắt đầu ở lúc rõ nhất

-- Một dải: đậm ở mép màn hình, trong suốt về phía giữa. rotation xoay gradient để đầu đậm nằm ở mép
local function makeBand(name: string, anchor: Vector2, rotation: number)
	local band = Instance.new("Frame")
	band.Name = name
	band.AnchorPoint = anchor
	band.Position = UDim2.fromScale(anchor.X, anchor.Y)
	band.BackgroundColor3 = LOOK.Color
	band.BackgroundTransparency = 1
	band.BorderSizePixel = 0
	local fade = Instance.new("UIGradient")
	fade.Rotation = rotation
	fade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.3, 0.5),
		NumberSequenceKeypoint.new(0.65, 0.86),
		NumberSequenceKeypoint.new(1, 1),
	})
	fade.Parent = band
	band.Parent = gui
	table.insert(bands, band)
end

local function resize()
	local size = gui.AbsoluteSize
	local thickness = math.floor(math.min(size.X, size.Y) * LOOK.Thickness + 0.5)
	for _, band in bands do
		local horizontal = band.Name == "Top" or band.Name == "Bottom"
		band.Size = if horizontal then UDim2.new(1, 0, 0, thickness) else UDim2.new(0, thickness, 1, 0)
	end
end

-- Độ đậm cần đạt: 0 khi không ở mức đỏ, đã chết hoặc chưa có Attribute
local function goalOpacity(): number
	local sanity = player:GetAttribute("Sanity")
	local redBelow = Config.Sanity.Tiers.Mid
	if type(sanity) ~= "number" or sanity <= 0 or sanity >= redBelow or player:GetAttribute("State") == "Dead" then
		return 0
	end
	return LOOK.OpacityStart + (LOOK.OpacityEnd - LOOK.OpacityStart) * (1 - sanity / redBelow)
end

local function render(dt: number)
	opacity += (goalOpacity() - opacity) * math.min(1, dt * LOOK.FadeSpeed)
	local visible = opacity > LOOK.HiddenBelow
	gui.Enabled = visible
	if not visible then
		pulseTime = 0
		return
	end
	pulseTime += dt
	local wave = 0.5 - 0.5 * math.cos(pulseTime * math.pi * 2 / LOOK.PulseSeconds)
	local transparency = 1 - opacity * (1 - LOOK.PulseAmount * wave)
	for _, band in bands do
		band.BackgroundTransparency = transparency
	end
end

function SanityVignette.Init(_controllers: { [string]: any })
	gui = Instance.new("ScreenGui")
	gui.Name = "SanityVignette"
	gui.DisplayOrder = LOOK.DisplayOrder
	gui.ScreenInsets = Enum.ScreenInsets.None -- phủ cả phần tai thỏ và thanh trên
	gui.ResetOnSpawn = false
	makeBand("Top", Vector2.new(0, 0), 90)
	makeBand("Bottom", Vector2.new(0, 1), -90)
	makeBand("Left", Vector2.new(0, 0), 0)
	makeBand("Right", Vector2.new(1, 0), 180)
end

function SanityVignette.Start()
	gui.Parent = player:WaitForChild("PlayerGui")
	resize()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	RunService.RenderStepped:Connect(render)
end

return SanityVignette
