--!strict
-- Lương cuối đêm, bản cơ bản (Tiến 18/12): theo số task cả đội làm xong.
-- Mỗi người của đêm nhận TasksDone × Config.Shop.PayPerTask, thắng cộng Config.Shop.WinBonus,
-- thắng boss (Reason "BossWin") cộng thêm giá 2 món đắt nhất shop.
-- Ghi attribute LastPay, LastPayTasks, LastPayBonus lên Player để màn tổng kết (Trường / Tâm) đọc.
-- Nghe NightDirector.Ended; NightProgress cũng nghe Ended và chờ vài giây rồi mới nhả dữ liệu, teleport về lobby,
-- nên tiền cộng ở đây kịp lưu.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local PlayerData = require(ReplicatedStorage.Shared.PlayerData)
local Types = require(ReplicatedStorage.Shared.Types)

local PayrollService = {}

local services: { [string]: any } = {}

-- Thưởng thắng boss: đủ mua 2 món đắt nhất shop
local function bossBonus(): number
	local prices = {}
	for _, price in Config.Items.Price do
		table.insert(prices, price)
	end
	table.sort(prices, function(a, b)
		return a > b
	end)
	return (prices[1] or 0) + (prices[2] or 0)
end

local function onEnded(result: Types.NightResult)
	local taskPay = math.max(0, result.TasksDone) * Config.Shop.PayPerTask
	local bonus = (if result.Won then Config.Shop.WinBonus else 0)
		+ (if result.Reason == "BossWin" then bossBonus() else 0)
	local pay = taskPay + bonus
	local list = services.NightDirector.Players()
	for _, p in list do
		PlayerData.Update(p, function(data)
			data.Money += pay
		end)
		p:SetAttribute("LastPayTaskCount", math.max(0, result.TasksDone))
		p:SetAttribute("LastPayTasks", taskPay)
		p:SetAttribute("LastPayBonus", bonus)
		p:SetAttribute("LastPay", pay)
	end
	print(
		`[PayrollService] Đêm {result.Night} {if result.Won then "thắng" else "thua"}: {result.TasksDone} task → +{pay} cho {#list} người`
	)
end

function PayrollService.Init(s: { [string]: any })
	services = s
end

function PayrollService.Start()
	services.NightDirector.Ended:Connect(onEnded)
end

return PayrollService
