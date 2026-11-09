--!strict
-- Controllers/Player/Minigame (cụm K3, client) · khung mini game, bản tạm chưa có giao diện
-- Server bắt đầu mini game thì ghi lên Player: InteractMinigame (loại, ví dụ "MG1") và InteractEnd
-- (giờ server sớm nhất được báo xong). Bản tạm chờ tới InteractEnd rồi tự gửi MinigameResult "Done";
-- vòng tiến độ của Interaction chạy theo InteractStart/InteractEnd nên vẫn thấy được.
-- Giao diện thật của từng mini game thay phần tự gửi này: chơi xong gửi "Done", bỏ cuộc gửi "Fail".
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local Minigame = {}

local player = Players.LocalPlayer
local session = 0 -- tăng mỗi lần đổi mini game; lượt cũ thấy khác số thì thôi gửi

local function onChanged()
	session += 1
	local mine = session
	local kind = player:GetAttribute("InteractMinigame")
	local id = player:GetAttribute("InteractId")
	if typeof(kind) ~= "string" or kind == "" or typeof(id) ~= "string" or id == "" then
		return
	end
	local finish = player:GetAttribute("InteractEnd")
	local remaining = if typeof(finish) == "number" then finish - workspace:GetServerTimeNow() else 0
	-- gửi trễ hơn InteractEnd một chút để chắc chắn qua mốc tối thiểu của server
	task.delay(math.max(remaining, 0) + Config.Interaction.MinigameSendDelay, function()
		if mine ~= session or player:GetAttribute("InteractId") ~= id then
			return -- mini game đã bị huỷ hoặc đổi sang vật khác
		end
		Net.Fire("MinigameResult", id, "Done")
	end)
end

function Minigame.Start()
	player:GetAttributeChangedSignal("InteractMinigame"):Connect(onChanged)
end

return Minigame
