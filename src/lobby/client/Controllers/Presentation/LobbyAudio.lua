--!strict
-- Controllers/Presentation/LobbyAudio (Lobby, cụm K7 Trình bày, phía client)
-- Phát nhạc nền ambience của Lobby (AudioDefs.Music.Lobby) bằng Audio API mới:
-- AudioPlayer → Wire → SoundService.AudioDeviceOutput. Mờ vào êm lúc vào sảnh và mờ tắt khi xe khởi hành sang đêm.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local AudioDefs = require(ReplicatedStorage.Shared.Defs.AudioDefs)
local Config = require(ReplicatedStorage.Shared.Config)

local OUTPUT_WAIT = 5
local LOAD_TIMEOUT = 10

local LobbyAudio = {}

local player = Players.LocalPlayer

local function getOutput(): AudioDeviceOutput
	local existing = SoundService:FindFirstChildWhichIsA("AudioDeviceOutput")
	if existing then
		return existing
	end
	local waited = SoundService:WaitForChild("AudioDeviceOutput", OUTPUT_WAIT)
	if waited and waited:IsA("AudioDeviceOutput") then
		return waited
	end
	local fallback = SoundService:FindFirstChildWhichIsA("AudioDeviceOutput")
	if fallback then
		return fallback
	end
	local created = Instance.new("AudioDeviceOutput")
	created.Parent = SoundService
	return created
end

function LobbyAudio.Start()
	local id = AudioDefs.Music.Lobby
	local def = AudioDefs.Sounds[id]
	if def == nil then
		warn(`[LobbyAudio] Không có âm "{id}" trong AudioDefs.Sounds`)
		return
	end
	local asset = if typeof(def.Asset) == "table" then (def.Asset :: { string })[1] or "" else def.Asset :: string
	if asset == "" then
		warn(`[LobbyAudio] Âm "{id}" chưa có Asset, bỏ qua`)
		return
	end

	local group = def.Group or "Music"
	local groupVol = AudioDefs.GroupVolumes[group] or 1
	local masterVol = AudioDefs.GroupVolumes.Master or 1
	local baseVolume = (def.Volume or 1) * groupVol * masterVol * Config.Music.Volume

	local audioPlayer = Instance.new("AudioPlayer")
	audioPlayer.Name = `Lobby_{id}`
	audioPlayer.Asset = asset
	audioPlayer.Looping = def.Looping ~= false
	audioPlayer.Volume = 0
	audioPlayer.Parent = SoundService

	local wire = Instance.new("Wire")
	wire.SourceInstance = audioPlayer
	wire.TargetInstance = getOutput()
	wire.Parent = audioPlayer

	local function startPlayback()
		if audioPlayer:IsDescendantOf(game) and not audioPlayer.IsPlaying then
			audioPlayer:Play()
		end
	end

	if audioPlayer.IsReady then
		startPlayback()
	else
		local conn: RBXScriptConnection
		conn = audioPlayer:GetPropertyChangedSignal("IsReady"):Connect(function()
			if audioPlayer.IsReady then
				conn:Disconnect()
				startPlayback()
			end
		end)
		task.delay(LOAD_TIMEOUT, function()
			conn:Disconnect()
			if not audioPlayer.IsReady and audioPlayer:IsDescendantOf(game) then
				warn(`[LobbyAudio] "{id}" không tải được {asset} sau {LOAD_TIMEOUT} giây`)
			end
		end)
	end

	local fadeIn = math.max(Config.Music.LobbyFadeInSeconds, 0.05)
	local fadeOut = math.max(Config.Music.LobbyFadeOutSeconds, 0.05)
	local level = 0
	local target = if player:GetAttribute("PadDeparting") == true then 0 else 1

	player:GetAttributeChangedSignal("PadDeparting"):Connect(function()
		target = if player:GetAttribute("PadDeparting") == true then 0 else 1
	end)

	RunService.Heartbeat:Connect(function(dt: number)
		if not audioPlayer:IsDescendantOf(game) then
			return
		end
		if target > level then
			if not audioPlayer.IsPlaying then
				return -- chờ file tải xong mới mờ vào từ 0
			end
			level = math.min(target, level + dt / fadeIn)
		elseif target < level then
			level = math.max(target, level - dt / fadeOut)
		else
			return
		end
		audioPlayer.Volume = baseVolume * level
	end)
end

return LobbyAudio
