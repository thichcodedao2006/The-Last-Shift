--!strict
-- ReplicatedFirst/LoadingScreen (cụm K7 Trình bày) · màn loading tạm (góp ý 11/12 #30, Nam 16/12)
-- Dùng chung cho place Lobby và place Night (cả hai project file trỏ vào file này).
-- Khung ảnh đen phủ kín màn hình (ảnh Art vẽ sau: điền ART_IMAGE) và một thanh loading ở dưới cùng.
--   - Vào place: thay màn loading mặc định của Roblox, chạy thanh theo tiến độ tải (game:IsLoaded, hàng đợi asset,
--     nhân vật xuất hiện), đủ rồi mờ dần. Đi từ Lobby sang (teleport) thì nhận luôn màn đang hiện từ Lobby nên
--     không bị nháy màn mặc định ở giữa.
--   - Sau khi tắt, ScreenGui "LoadingScreen" vẫn nằm trong PlayerGui (ẩn) để chỗ khác dùng lại:
--       Lobby: Controllers/UI/TeleportScreen đưa bản sao vào TeleportService:SetTeleportGui (màn lúc teleport).
--       Night: Controllers/Presentation/EndTransition hiện lại khung đen khi hết đêm (màn kết thúc tạm).
-- Chỉ dùng service có sẵn, không require gì trong ReplicatedStorage (ReplicatedFirst chạy trước khi tải xong).
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")

local ART_IMAGE = "" -- ✻ ảnh nền Art vẽ (rbxassetid://...). Trống thì chỉ là khung đen

local LOOK = {
	Background = Color3.fromRGB(0, 0, 0),
	BarHeight = 6,          -- px, thanh loading sát mép dưới
	BarBack = Color3.fromRGB(40, 40, 40),
	BarFill = Color3.fromRGB(230, 200, 140),
	TextSize = 18,          -- px (tối thiểu 14)
	TextColor = Color3.fromRGB(220, 220, 220),
	TextGap = 12,           -- px giữa chữ và thanh
	Font = Font.new("rbxasset://fonts/families/SpecialElite.json"),
	MinSeconds = 1.5,       -- hiện ít nhất bấy nhiêu giây cho khỏi chớp
	MaxSeconds = 30,        -- tải quá lâu thì vẫn tắt
	FadeSeconds = 0.6,
	BarSmooth = 6,          -- thanh đuổi theo tiến độ thật (càng lớn càng nhanh)
}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

-- Dựng màn (hoặc nhận màn mang theo từ Lobby lúc teleport)
local function build(): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = "LoadingScreen"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1000
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local frame = Instance.new("ImageLabel")
	frame.Name = "Frame"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = LOOK.Background
	frame.BorderSizePixel = 0
	frame.Image = ART_IMAGE
	frame.ScaleType = Enum.ScaleType.Crop
	frame.Parent = gui

	local back = Instance.new("Frame")
	back.Name = "Bar"
	back.AnchorPoint = Vector2.new(0, 1)
	back.Position = UDim2.fromScale(0, 1)
	back.Size = UDim2.new(1, 0, 0, LOOK.BarHeight)
	back.BackgroundColor3 = LOOK.BarBack
	back.BorderSizePixel = 0
	back.Parent = frame

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = LOOK.BarFill
	fill.BorderSizePixel = 0
	fill.Parent = back

	local label = Instance.new("TextLabel")
	label.Name = "Status"
	label.AnchorPoint = Vector2.new(0.5, 1)
	label.Position = UDim2.new(0.5, 0, 1, -(LOOK.BarHeight + LOOK.TextGap))
	label.Size = UDim2.new(1, -40, 0, LOOK.TextSize + 6)
	label.BackgroundTransparency = 1
	label.FontFace = LOOK.Font
	label.TextSize = LOOK.TextSize
	label.TextColor3 = LOOK.TextColor
	label.Text = "Loading..."
	label.Parent = frame

	return gui
end

local arriving = TeleportService:GetArrivingTeleportGui()
local gui = if arriving and arriving.Name == "LoadingScreen" then arriving else build()
gui.Enabled = true
gui.Parent = playerGui
ReplicatedFirst:RemoveDefaultLoadingScreen()

local frame = gui:WaitForChild("Frame") :: ImageLabel
local fill = frame:WaitForChild("Bar"):WaitForChild("Fill") :: Frame
local status = frame:WaitForChild("Status") :: TextLabel
local bar = frame:WaitForChild("Bar") :: Frame
frame.BackgroundTransparency = 0
frame.ImageTransparency = 0
bar.Visible = true
status.Visible = true
status.Text = "Loading..."

-- Tiến độ thật 0..1: tải game 50%, hàng đợi asset 40%, nhân vật 10%
local started = os.clock()
local startQueue = math.max(ContentProvider.RequestQueueSize, 1)
local function progress(): number
	local loaded = if game:IsLoaded() then 1 else 0
	local queue = ContentProvider.RequestQueueSize
	local assets = if loaded == 1 then math.clamp(1 - queue / math.max(startQueue, queue, 1), 0, 1) else 0
	local character = if player.Character and player.Character:FindFirstChild("HumanoidRootPart") then 1 else 0
	return loaded * 0.5 + assets * 0.4 + character * 0.1
end

local shown = 0
while true do
	local dt = task.wait()
	local target = progress()
	shown += (target - shown) * math.min(1, dt * LOOK.BarSmooth)
	fill.Size = UDim2.fromScale(shown, 1)
	local elapsed = os.clock() - started
	if (target >= 0.999 and elapsed >= LOOK.MinSeconds) or elapsed >= LOOK.MaxSeconds then
		break
	end
end
fill.Size = UDim2.fromScale(1, 1)
status.Text = ""

local info = TweenInfo.new(LOOK.FadeSeconds)
TweenService:Create(frame, info, { BackgroundTransparency = 1, ImageTransparency = 1 }):Play()
bar.Visible = false
status.Visible = false
task.wait(LOOK.FadeSeconds)
gui.Enabled = false
-- Để lại trong PlayerGui (ẩn) cho TeleportScreen / EndTransition dùng lại
