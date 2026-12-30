--!strict
-- Lương cuối đêm (Tiến 18/12, sửa 30/12): ai làm xong bao nhiêu task thì nhận tiền bấy nhiêu task.
-- Task tính cho người làm bước cuối, như cột task của màn tổng kết (Night/NightSummary); người giúp không có tiền.
-- Mỗi người của đêm nhận số task của mình × Config.Shop.PayPerTask, thắng cộng Config.Shop.WinBonus,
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
local tasksBy: { [number]: number } = {} -- UserId → số task tự làm xong trong đêm này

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
	local bonus = (if result.Won then Config.Shop.WinBonus else 0)
		+ (if result.Reason == "BossWin" then bossBonus() else 0)
	print(`[PayrollService] Đêm {result.Night} {if result.Won then "thắng" else "thua"}, cả đội {result.TasksDone} task`)
	for _, p in services.NightDirector.Players() do
		local count = tasksBy[p.UserId] or 0
		local taskPay = count * Config.Shop.PayPerTask
		local pay = taskPay + bonus
		PlayerData.Update(p, function(data)
			data.Money += pay
		end)
		p:SetAttribute("LastPayTaskCount", count)
		p:SetAttribute("LastPayTasks", taskPay)
		p:SetAttribute("LastPayBonus", bonus)
		p:SetAttribute("LastPay", pay)
		print(`[PayrollService] {p.Name}: {count} task → +{pay} (thưởng {bonus})`)
	end
end

function PayrollService.Init(s: { [string]: any })
	services = s
end

function PayrollService.Start()
	services.TaskService.TaskDone:Connect(function(_taskId: string, finisher: Player, _helpers: { Player })
		tasksBy[finisher.UserId] = (tasksBy[finisher.UserId] or 0) + 1
	end)
	services.NightDirector.Ended:Connect(onEnded)

	-- Vào ca mới thì đếm lại từ 0
	local state = ReplicatedStorage:WaitForChild("NightState", 10)
	if state then
		state:GetAttributeChangedSignal("Phase"):Connect(function()
			if state:GetAttribute("Phase") == "Night" then
				table.clear(tasksBy)
			end
		end)
	end
end

return PayrollService
