--!strict
-- Controllers/Debug/Fly (phía client của lệnh /debug fly, xem Services/Core/DebugFly)
-- Server bật Attribute DebugFly (tốc độ) trên người chơi thì bay xuyên vật: tắt va chạm của nhân vật,
-- đặt vận tốc theo phím mỗi frame (thắng cả trọng lực). Tắt Attribute thì trả va chạm như cũ.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local ATTRIBUTE = "DebugFly"
local BOOST = 2 -- giữ Shift: nhanh gấp bấy nhiêu

local Fly = {}

local player = Players.LocalPlayer
local connections: { RBXScriptConnection } = {}
local savedCollide: { [BasePart]: boolean } = {}

local function key(code: Enum.KeyCode): number
	return if UserInputService:IsKeyDown(code) then 1 else 0
end

local function stop()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	for part, collide in savedCollide do
		if part.Parent then
			part.CanCollide = collide
		end
	end
	table.clear(savedCollide)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.PlatformStand = false
		humanoid:ChangeState(Enum.HumanoidStateType.Freefall) -- rơi xuống đất rồi đi tiếp bình thường
	end
end

local function start()
	stop()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if character == nil or humanoid == nil or root == nil or not root:IsA("BasePart") then
		return
	end
	humanoid.PlatformStand = true
	-- Xuyên vật: tắt va chạm mọi part của nhân vật mỗi bước vật lý (Humanoid hay bật lại)
	table.insert(connections, RunService.Stepped:Connect(function()
		for _, part in character:GetDescendants() do
			if part:IsA("BasePart") then
				if savedCollide[part] == nil then
					savedCollide[part] = part.CanCollide
				end
				part.CanCollide = false
			end
		end
	end))
	table.insert(connections, RunService.Heartbeat:Connect(function()
		local speed = player:GetAttribute(ATTRIBUTE)
		if typeof(speed) ~= "number" then
			return
		end
		local camera = workspace.CurrentCamera
		local look = camera.CFrame.LookVector
		local right = camera.CFrame.RightVector
		local move = look * (key(Enum.KeyCode.W) - key(Enum.KeyCode.S))
			+ right * (key(Enum.KeyCode.D) - key(Enum.KeyCode.A))
			+ Vector3.yAxis * (key(Enum.KeyCode.Space) - key(Enum.KeyCode.LeftControl))
		if move.Magnitude > 0 then
			move = move.Unit * speed * (if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then BOOST else 1)
		end
		root.AssemblyLinearVelocity = move
		root.AssemblyAngularVelocity = Vector3.zero
		local flat = Vector3.new(look.X, 0, look.Z)
		if flat.Magnitude > 0.01 then
			root.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
		end
	end))
end

local function refresh()
	if typeof(player:GetAttribute(ATTRIBUTE)) == "number" then
		if #connections == 0 then
			start()
		end
	elseif #connections > 0 then
		stop()
	end
end

function Fly.Start()
	player:GetAttributeChangedSignal(ATTRIBUTE):Connect(refresh)
	player.CharacterAdded:Connect(function()
		for _, connection in connections do -- nhân vật cũ đã mất: bỏ kết nối cũ
			connection:Disconnect()
		end
		table.clear(connections)
		table.clear(savedCollide)
		task.defer(refresh)
	end)
end

return Fly
