--!strict
-- Sau mỗi đêm: lưu tiến trình rồi đưa cả nhóm về lobby 
--   Thắng Đêm N: mở Đêm N+1 cho mọi người của đêm còn trong trận (kể cả người đã hết sanity), hoặc chỉ những người
--   trong result.Unlocked nếu có (đêm chạy về nhà an toàn, tới 6h).
--   Lương và XP chưa làm: chỗ cộng tiền đánh dấu TODO (PayrollService).
-- Vào thẳng map, không qua xe ở lobby (không phải reserved server): đưa về lobby.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local PlayerData = require(ReplicatedStorage.Shared.PlayerData)
local Places = require(ReplicatedStorage.Shared.Places)
local Types = require(ReplicatedStorage.Shared.Types)

local RESULT_SECONDS = 20 -- đứng xem kết quả và bảng tổng kết (EndTransition) bấy nhiêu giây rồi mới về lobby
local MAX_NIGHT = 2 -- game chỉ còn 2 đêm (14/12)
local TELEPORT_ATTEMPTS = 3
local DATA_WAIT_SECONDS = 10

local NightProgress = {}

local services: { [string]: any } = {}

-- Nhả khóa dữ liệu rồi teleport về lobby. Lỗi hết lượt thì kick để người chơi vào lại từ lobby
local function sendToLobby(list: { Player })
	if RunService:IsStudio() then
		print(`[NightProgress] Studio: bỏ qua teleport về lobby ({#list} người)`)
		return
	end
	for _, p in list do
		PlayerData.Release(p)
	end
	for attempt = 1, TELEPORT_ATTEMPTS do
		local present = {}
		for _, p in list do
			if p.Parent ~= nil then
				table.insert(present, p)
			end
		end
		if #present == 0 then
			return
		end
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(Places.Lobby, present)
		end)
		if ok then
			return
		end
		warn(`[NightProgress] Teleport về lobby lỗi ({attempt}/{TELEPORT_ATTEMPTS}): {err}`)
		task.wait(attempt * 2)
	end
	for _, p in list do
		if p.Parent ~= nil then
			p:Kick("Không về được sảnh chờ. Bạn vào lại game giúp nhé.")
		end
	end
end

local function onEnded(result: Types.NightResult)
	local list = services.NightDirector.Players()
	if result.Won then
		local nextNight = math.min(result.Night + 1, MAX_NIGHT)
		-- Unlocked (Thành 17/12): đêm chạy về nhà an toàn, tới 6h chỉ ai về tới mới được mở
		local unlocked = result.Unlocked or list
		for _, p in unlocked do
			PlayerData.Update(p, function(data)
				data.UnlockedNight = math.max(data.UnlockedNight, nextNight)
			end)
		end
		print(`[NightProgress] Thắng Đêm {result.Night}: mở tới Đêm {nextNight} cho {#unlocked}/{#list} người`)
	end
	-- TODO PayrollService: cộng lương/XP theo bảng GDD 4.12 tại đây, trước khi về lobby

	-- Thắng boss: màn kết (Presentation/StoryScreen) che bảng tổng kết một lúc, chờ thêm bấy nhiêu
	task.wait(RESULT_SECONDS + (if result.Reason == "BossWin" then Config.Story.Ending.ExtraResultSeconds else 0))
	sendToLobby(services.NightDirector.Players())
end

-- Server thường của place Map (không phải server riêng do xe ở lobby tạo) thì không chơi được
local function guardDirectJoin()
	if RunService:IsStudio() or game.PrivateServerId ~= "" then
		return
	end
	local function bounce(p: Player)
		local deadline = os.clock() + DATA_WAIT_SECONDS
		while PlayerData.Get(p) == nil and p.Parent ~= nil and os.clock() < deadline do
			task.wait(0.5)
		end
		sendToLobby({ p })
	end
	Players.PlayerAdded:Connect(bounce)
	for _, p in Players:GetPlayers() do
		task.spawn(bounce, p)
	end
end

function NightProgress.Init(s: { [string]: any })
	services = s
end

function NightProgress.Start()
	guardDirectJoin()
	services.NightDirector.Ended:Connect(function(result: Types.NightResult)
		task.spawn(onEnded, result) -- onEnded có chờ: không giữ chân các handler khác của Ended
	end)
end

return NightProgress