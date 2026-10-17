-- Controller mẫu để thử Rojo; xóa khi đã có controller thật
local Players = game:GetService("Players")

local HelloController = {}

function HelloController.Start()
	print("[HelloController] Xin chào " .. Players.LocalPlayer.Name)
end

return HelloController