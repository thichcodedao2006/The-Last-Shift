--!strict
-- Controllers/Presentation/EndTransition (cụm K7 Trình bày) · chuyển cảnh hết đêm (góp ý #30, Nam 16/12)
-- NightState.Phase sang "Ended" thì mờ dần vào khung đen của màn loading (PlayerGui.LoadingScreen do
-- ReplicatedFirst/LoadingScreen dựng) và hiện kết quả: tạm thay cho màn kết thúc tới khi Art vẽ ảnh và có màn tổng
-- kết thật. Đọc NightState.Result ("Won" / "Lost", NightDirector ghi). Thanh loading ẩn.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local EndTransition = {}

local LOOK = {
	DelaySeconds = 1.5, -- chờ chút sau khi hết đêm rồi mới tối màn
	FadeSeconds = 1.2,
	TitleSize = 48,
	TitleColor = Color3.fromRGB(235, 225, 200),
	TitleFont = Font.new("rbxasset://fonts/families/SpecialElite.json"),
	Won = "SHIFT SURVIVED",
	Lost = "SHIFT FAILED",
}

local shownOnce = false

local function show(nightState: Instance)
	if shownOnce then
		return
	end
	shownOnce = true
	task.wait(LOOK.DelaySeconds)
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = playerGui:WaitForChild("LoadingScreen", 10)
	if gui == nil or not gui:IsA("ScreenGui") then
		warn("[EndTransition] Không thấy PlayerGui.LoadingScreen (ReplicatedFirst/LoadingScreen)")
		return
	end
	local frame = gui:FindFirstChild("Frame")
	if frame == nil or not frame:IsA("ImageLabel") then
		return
	end
	local bar = frame:FindFirstChild("Bar")
	if bar and bar:IsA("GuiObject") then
		bar.Visible = false
	end
	local status = frame:FindFirstChild("Status")
	if status and status:IsA("GuiObject") then
		status.Visible = false
	end
	local title = frame:FindFirstChild("Result")
	if title == nil then
		local label = Instance.new("TextLabel")
		label.Name = "Result"
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Position = UDim2.fromScale(0.5, 0.5)
		label.Size = UDim2.new(1, -40, 0, LOOK.TitleSize + 10)
		label.BackgroundTransparency = 1
		label.FontFace = LOOK.TitleFont
		label.TextSize = LOOK.TitleSize
		label.TextColor3 = LOOK.TitleColor
		label.Parent = frame
		title = label
	end
	local resultLabel = title :: TextLabel
	resultLabel.Text = if nightState:GetAttribute("Result") == "Won" then LOOK.Won else LOOK.Lost
	resultLabel.TextTransparency = 1
	frame.BackgroundTransparency = 1
	frame.ImageTransparency = 1
	gui.Enabled = true
	local info = TweenInfo.new(LOOK.FadeSeconds)
	TweenService:Create(frame, info, { BackgroundTransparency = 0, ImageTransparency = 0 }):Play()
	TweenService:Create(resultLabel, info, { TextTransparency = 0 }):Play()
end

function EndTransition.Start()
	local nightState = ReplicatedStorage:WaitForChild("NightState")
	local function check()
		if nightState:GetAttribute("Phase") == "Ended" then
			task.spawn(show, nightState)
		end
	end
	nightState:GetAttributeChangedSignal("Phase"):Connect(check)
	check()
end

return EndTransition
