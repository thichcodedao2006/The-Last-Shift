--!strict
-- Controllers/UI/TeleportScreen (Lobby, cụm K7 Trình bày) · màn lúc teleport Lobby → Night (góp ý #30, Nam 16/12)
-- Lấy màn "LoadingScreen" do ReplicatedFirst/LoadingScreen dựng (khung đen + thanh loading), bật lại, đặt làm
-- TeleportGui: lúc xe chạy sang place đêm người chơi thấy khung đen thay vì màn teleport mặc định, sang tới nơi
-- Màn này hiện ngay từ lúc chủ phòng bấm START (attribute PadDeparting), không đợi Roblox bắt đầu teleport.
-- ReplicatedFirst/LoadingScreen bên Night nhận tiếp màn này rồi chạy thanh tới khi tải xong.
local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")

local TeleportScreen = {}

function TeleportScreen.Start()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local source = playerGui:WaitForChild("LoadingScreen", 30)
	if source == nil or not source:IsA("ScreenGui") then
		warn("[TeleportScreen] Không thấy PlayerGui.LoadingScreen (ReplicatedFirst/LoadingScreen): teleport dùng màn mặc định")
		return
	end
	local gui = source:Clone()
	gui.Enabled = true
	local frame = gui:FindFirstChild("Frame")
	if frame and frame:IsA("ImageLabel") then
		frame.BackgroundTransparency = 0
		frame.ImageTransparency = 0
		local bar = frame:FindFirstChild("Bar")
		local status = frame:FindFirstChild("Status")
		if bar and bar:IsA("Frame") then
			bar.Visible = true
			local fill = bar:FindFirstChild("Fill")
			if fill and fill:IsA("Frame") then
				fill.Size = UDim2.fromScale(0, 1)
			end
		end
		if status and status:IsA("TextLabel") then
			status.Visible = true
			status.Text = "Heading to the night shift..."
		end
	end
	TeleportService:SetTeleportGui(gui)

	local waiting: ScreenGui? = nil
	player:GetAttributeChangedSignal("PadDeparting"):Connect(function()
		if waiting then
			waiting:Destroy()
			waiting = nil
		end
		if player:GetAttribute("PadDeparting") then
			local copy = gui:Clone()
			copy.Name = "DepartScreen"
			copy.Parent = playerGui
			waiting = copy
		end
	end)
end

return TeleportScreen
