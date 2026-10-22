--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service này dùng để kiểm soát luật chơi của 1 đêm
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

local NightDirector = {}

NightDirector.Ended = Signal.new() :: Signal.Signal<Types.NightResult>

function NightDirector.Night(): number
	return Config.Dev.Night -- hiện chưa có khu Teleport nên lấy dữ liệu mặc định từ Dev.Night trong Config
end

function NightDirector.Players(): { Player }
	return Players:GetPlayers()
end

return NightDirector