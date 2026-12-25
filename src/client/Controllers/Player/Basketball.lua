--!strict
-- Controllers/Player/Basketball (Sinh 25/12) · ném và thả quả bóng rổ đang cầm, tiếng bóng nảy.
-- Attribute CarryBall trên Player do server World/BasketballService ghi. Chuột trái: ném. G: thả.
-- Chọn ô đồ lúc đang cầm bóng thì Player/Items thả bóng trước.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local AudioDefs = require(ReplicatedStorage.Shared.Defs.AudioDefs)
local HA = require(ReplicatedStorage:WaitForChild("HoatAnhNguoiChoi")) :: any
local Net = require(ReplicatedStorage.Shared.Net)
local Cursor = require(script.Parent.Cursor)
local Input = require(script.Parent.Input)

local Basketball = {}

local CARRY = "CarryBall"
local SOUND = "Mot_BongNay"
local THROW_ANIM = "NemDo"

local player = Players.LocalPlayer
local controllers: { [string]: any } = {}

local function busy(): boolean
	local interacting = player:GetAttribute("InteractId")
	return Cursor.IsFree() or (typeof(interacting) == "string" and interacting ~= "")
end

function Basketball.Init(c: { [string]: any })
	controllers = c
end

-- Giữ sẵn file tiếng nảy trong bộ nhớ: không có thì cú nảy đầu tiên kêu trễ khoảng nửa giây
local function preload()
	local asset = AudioDefs.Sounds[SOUND].Asset
	local keep = Instance.new("AudioPlayer")
	keep.Name = "Preload_" .. SOUND
	keep.Asset = if typeof(asset) == "table" then asset[1] else asset :: string
	keep.Parent = SoundService
end

function Basketball.Start()
	preload()
	Input.Pressed:Connect(function(action)
		if player:GetAttribute(CARRY) ~= true or busy() then
			return
		end
		if action == "UseItem" then
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				HA.Phat(humanoid, THROW_ANIM)
			end
			Net.Fire("BallAction", true)
		elseif action == "Drop" then
			Net.Fire("BallAction", false)
		end
	end)

	Net.OnClient("Fx", function(kind: any, ball: any, strength: any)
		if kind ~= "BallBounce" or typeof(ball) ~= "Instance" or not ball:IsA("BasePart") then
			return -- bóng chưa tải về client (StreamingEnabled) thì ball là nil
		end
		local handle = controllers.Audio.Attach(SOUND, ball)
		if handle and typeof(strength) == "number" then
			handle:SetVolume(strength)
		end
	end)
end

return Basketball
