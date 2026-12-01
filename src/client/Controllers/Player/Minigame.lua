--!strict
-- Controllers/Player/Minigame (cụm K3, client) · khung mini game, bản tạm chưa có giao diện
-- Server bắt đầu mini game thì ghi lên Player: InteractMinigame (loại, ví dụ "MG1") và InteractEnd
-- (giờ server sớm nhất được báo xong). Bản tạm chờ tới InteractEnd rồi tự gửi MinigameResult "Done";
-- vòng tiến độ của Interaction chạy theo InteractStart/InteractEnd nên vẫn thấy được.
-- Giao diện thật của từng mini game thay phần tự gửi này: chơi xong gửi "Done", bỏ cuộc gửi "Fail".
-- Loại nào đã có giao diện (MinigameUI gọi Minigame.Claim) thì bản tạm bỏ qua; giao diện gửi kết quả qua Minigame.Report.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local Minigame = {}

local player = Players.LocalPlayer
local session = 0 -- tăng mỗi lần đổi mini game; lượt cũ thấy khác số thì thôi gửi
local claimed: { [string]: boolean } = {} -- loại mini game đã có giao diện riêng

local function onChanged()
	session += 1
	local mine = session
	local kind = player:GetAttribute("InteractMinigame")
	local id = player:GetAttribute("InteractId")
	if typeof(kind) ~= "string" or kind == "" or typeof(id) ~= "string" or id == "" then
		return
	end
	if claimed[kind] then
		return -- giao diện của loại này tự gửi kết quả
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

-- Giao diện mini game nhận một loại (ví dụ "MG1"): bản tạm thôi tự gửi "Done" cho loại đó
function Minigame.Claim(kind: string)
	claimed[kind] = true
end

-- Giao diện báo kết quả cho server: "Done" khi chơi xong, "Fail" khi bỏ cuộc
function Minigame.Report(id: string, result: "Done" | "Fail")
	Net.Fire("MinigameResult", id, result)
end

-- Giao diện báo xong một phần (MG4: treo xong chìa thứ n) để thế giới hiện ngay; không làm xong bước
function Minigame.Progress(id: string, part: number)
	Net.Fire("MinigameResult", id, "Progress:" .. tostring(part))
end

function Minigame.Start()
	player:GetAttributeChangedSignal("InteractMinigame"):Connect(onChanged)
end

return Minigame
