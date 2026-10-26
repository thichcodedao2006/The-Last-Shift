--!strict
-- Server/Util/Validate
-- Hàm kiểm tra dùng chung cho handler nhận gói từ client.
-- Net đã lo kiểu và tần suất; Validate lo nội dung: đứng đủ gần chưa, đã hồi xong chưa, trạng thái có cho phép không.
-- Mọi hàm trả về boolean: false thì handler lặng lẽ bỏ yêu cầu.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local PlayerState = require(ServerScriptService.Services.Player.PlayerState)

-- Vị trí trên server chậm hơn máy người chơi một chút; dư 2 stud để không từ chối oan
local DISTANCE_TOLERANCE = 2

local Validate = {}

-- Thời điểm hồi xong của từng hành động, theo từng người
local readyAt: { [Player]: { [string]: number } } = {}

local function rootOf(p: Player): BasePart?
	local character = p.Character
	if character == nil then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function positionOf(target: Vector3 | Instance): Vector3?
	if typeof(target) == "Vector3" then
		return target
	end
	if target:IsA("BasePart") then
		return target.Position
	end
	if target:IsA("Model") then
		return target:GetPivot().Position
	end
	return nil
end

function Validate.Near(p: Player, target: Vector3 | Instance, maxDistance: number): boolean
	local root = rootOf(p)
	local position = positionOf(target)
	if root == nil or position == nil then
		return false
	end
	return (root.Position - position).Magnitude <= maxDistance + DISTANCE_TOLERANCE
end

function Validate.Cooldown(p: Player, key: string, seconds: number): boolean
	local now = os.clock()
	local perPlayer = readyAt[p]
	if perPlayer == nil then
		perPlayer = {}
		readyAt[p] = perPlayer
	end
	local readyTime = perPlayer[key]
	if readyTime and now < readyTime then
		return false
	end
	perPlayer[key] = now + seconds
	return true
end

function Validate.StateIs(p: Player, ...: Types.PlayerStateName): boolean
	return table.find({ ... }, PlayerState.Get(p)) ~= nil
end

Players.PlayerRemoving:Connect(function(p)
	readyAt[p] = nil
end)

return Validate