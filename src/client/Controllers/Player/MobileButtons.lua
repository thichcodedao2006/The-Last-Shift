--!strict
-- Nút cảm ứng cho mobile: chỉ tạo giao diện và gắn vào Input, không xử lý hành động.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Input = require(script.Parent.Input)

type ButtonSpec = { action: Input.Action, text: string, pos: UDim2 }


-- 5 nút chỉ hiển thị trên mobile (chờ thiết kế trên giao diện để nối code vào đây)
-- Riêng nút đèn pin là HUD cho toàn bộ nền tảng nên không thêm vào đây

-- local BUTTONS: { ButtonSpec } = {
-- 	{ action = "Sprint",   text = "Run",  pos = UDim2.new(1, -110, 1, -110) },
-- 	{ action = "Interact", text = "Interact",     pos = UDim2.new(1, -200, 1, -130) },
-- 	{ action = "Crouch",   text = "Sit down",  pos = UDim2.new(1, -110, 1, -200) },
-- 	{ action = "Ping",     text = "Ping",  pos = UDim2.new(1, -290, 1, -110) },
-- 	{ action = "Drop",     text = "Drop",   pos = UDim2.new(1, -200, 1, -220) },
-- }

local MobileButtons = {}

function MobileButtons.Start()
	local gui = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("MobileButtons") :: ScreenGui
	gui.Enabled = UserInputService.TouchEnabled
	if not gui.Enabled then
		return
	end

	for _, child in gui:GetDescendants() do
		local action = child:GetAttribute("Action")
		if child:IsA("GuiButton") and typeof(action) == "string" then
			Input.BindButton(action :: Input.Action, child)
		end
	end
end

return MobileButtons