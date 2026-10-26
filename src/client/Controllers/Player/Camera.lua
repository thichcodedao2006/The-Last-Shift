--!strict
-- Góc nhìn thứ nhất.
local Players = game:GetService("Players")

local Camera = {}

function Camera.Start()
	Players.LocalPlayer.CameraMode = Enum.CameraMode.LockFirstPerson
end

return Camera