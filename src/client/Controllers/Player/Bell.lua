--!strict
-- Controllers/Player/Bell (Sinh 25/12) · tiếng cái chuông ở kho quân trang khi có người bấm E (server World/BellService).
-- Bấm dồn thì tiếng cũ tắt nhanh rồi tiếng mới kêu, khỏi chồng nhiều tiếng lên nhau.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local Bell = {}

local SOUND = "Mot_ChuongBao"
local CUT_SECONDS = 0.08
local SCARE_CUT_SECONDS = 0.1

local controllers: { [string]: any } = {}
local playing: any = nil

function Bell.Init(c: { [string]: any })
	controllers = c
end

function Bell.Start()
	Net.OnClient("Fx", function(kind: any, bell: any)
		if kind == "BellScare" and playing then
			playing:Stop(SCARE_CUT_SECONDS) -- cảnh hù 2D của chính mình: chuông tắt ngang
			playing = nil
			return
		end
		if kind ~= "BellRing" or typeof(bell) ~= "Instance" or not bell:IsA("Model") then
			return -- chuông chưa tải về client (StreamingEnabled) thì bell là nil
		end
		if playing then
			playing:Stop(CUT_SECONDS)
		end
		playing = controllers.Audio.PlayAt(SOUND, bell:GetPivot().Position)
	end)
end

return Bell
