--!strict
-- Bật PlayerData cho place này: tải khi vào, lưu định kỳ, nhả khóa khi rời
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerData = require(ReplicatedStorage.Shared.PlayerData)

local PlayerDataService = {}

function PlayerDataService.Start()
	PlayerData.Start()
end

return PlayerDataService