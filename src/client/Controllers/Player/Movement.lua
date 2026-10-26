--!strict
-- Nghe Input, xin server chạy và đi chậm. Không tự đổi tốc độ: server quyết định.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Input = require(script.Parent.Input)

local Movement = {}

-- HUD có thể nghe để hiện biểu tượng đi chậm
Movement.SlowChanged = Signal.new() :: Signal.Signal<boolean>

local player = Players.LocalPlayer
local slow = false

local function setSlow(on: boolean)
	if slow == on then
		return
	end
	slow = on
	Net.Fire("Crouch", on)
	Movement.SlowChanged:Fire(on)
end

function Movement.IsSlow(): boolean
	return slow
end

function Movement.Start()
	Input.Pressed:Connect(function(action)
		if action == "Sprint" then
			setSlow(false) -- đang đi chậm mà bấm chạy thì thôi đi chậm
			Net.Fire("Sprint", true)
		elseif action == "Crouch" then
			setSlow(not slow) -- bấm C để bật, bấm lần nữa để tắt
		end
	end)

	Input.Released:Connect(function(action)
		if action == "Sprint" then
			Net.Fire("Sprint", false)
		end
	end)

	-- Hồi sinh thì về đi thường, cho client và server khớp nhau
	player.CharacterAdded:Connect(function()
		setSlow(false)
	end)
end

return Movement