--!strict
-- Lobby HUD: thông báo ngắn (LobbyNotice) và dòng trạng thái góc trên trái (lương, đêm đã mở)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local SHOW_SECONDS = 3

local NoticeController = {}

local player = Players.LocalPlayer
local toast: TextLabel = nil :: any
local status: TextLabel = nil :: any
local showToken = 0

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "LobbyHud"
	gui.ResetOnSpawn = false

	toast = Instance.new("TextLabel")
	toast.Name = "Toast"
	toast.AnchorPoint = Vector2.new(0.5, 0)
	toast.Position = UDim2.new(0.5, 0, 0, 60)
	toast.Size = UDim2.new(0, 520, 0, 44)
	toast.BackgroundColor3 = Color3.fromRGB(20, 22, 20)
	toast.BackgroundTransparency = 0.25
	toast.TextColor3 = Color3.fromRGB(240, 236, 220)
	toast.Font = Enum.Font.GothamBold
	toast.TextSize = 18
	toast.TextWrapped = true
	toast.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = toast
	toast.Parent = gui

	status = Instance.new("TextLabel")
	status.Name = "Status"
	status.Position = UDim2.new(0, 16, 0, 16)
	status.Size = UDim2.new(0, 320, 0, 28)
	status.BackgroundTransparency = 1
	status.TextColor3 = Color3.fromRGB(240, 236, 220)
	status.TextStrokeTransparency = 0.5
	status.Font = Enum.Font.GothamMedium
	status.TextSize = 16
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.Parent = gui

	gui.Parent = player:WaitForChild("PlayerGui")
end

local function refreshStatus()
	local money = player:GetAttribute("Money")
	local night = player:GetAttribute("UnlockedNight")
	if money == nil then
		status.Text = "Đang tải dữ liệu..."
	else
		status.Text = `Lương: {money}  ·  Đã mở: Đêm {night}`
	end
end

local function show(text: string)
	showToken += 1
	local token = showToken
	toast.Text = text
	toast.Visible = true
	task.delay(SHOW_SECONDS, function()
		if token == showToken then
			toast.Visible = false
		end
	end)
end

function NoticeController.Start()
	build()
	refreshStatus()
	player:GetAttributeChangedSignal("Money"):Connect(refreshStatus)
	player:GetAttributeChangedSignal("UnlockedNight"):Connect(refreshStatus)
	Net.OnClient("LobbyNotice", function(text: any)
		if typeof(text) == "string" then
			show(text)
		end
	end)
end

return NoticeController