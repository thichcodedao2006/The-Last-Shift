--!strict
-- Phát đồ mua ở lobby vào ô đồ lúc bắt đầu đêm (Tiến 18/12).
-- Nghe NightState.Phase đổi sang "Night": mỗi người của đêm lấy PlayerData.Loadout, ItemService.Give từng món,
-- món nào vào túi được thì xoá khỏi Loadout (đồ dùng một đêm, không quay lại lobby). Túi đầy thì giữ lại cho lần sau.
-- Dữ liệu người chơi chưa tải xong thì chờ tối đa Config.Shop.GiveWaitSeconds.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local PlayerData = require(ReplicatedStorage.Shared.PlayerData)

local LoadoutService = {}

local services: { [string]: any } = {}

local function giveTo(p: Player)
	local deadline = os.clock() + Config.Shop.GiveWaitSeconds
	while PlayerData.Get(p) == nil and p.Parent ~= nil and os.clock() < deadline do
		task.wait(0.5)
	end
	local data = PlayerData.Get(p)
	if data == nil or #data.Loadout == 0 then
		return
	end
	local given, kept = {}, {}
	for _, id in data.Loadout do
		if services.ItemService.Give(p, id) then
			table.insert(given, id)
		else
			table.insert(kept, id)
		end
	end
	PlayerData.Update(p, function(d)
		d.Loadout = kept
	end)
	print(
		`[LoadoutService] {p.Name}: phát {table.concat(given, ", ")}{if #kept > 0
			then ` · giữ lại {table.concat(kept, ", ")}`
			else ""}`
	)
end

local function onNightStart()
	for _, p in services.NightDirector.Players() do
		task.spawn(giveTo, p)
	end
end

function LoadoutService.Init(s: { [string]: any })
	services = s
end

function LoadoutService.Start()
	local nightState = ReplicatedStorage:WaitForChild("NightState")
	nightState:GetAttributeChangedSignal("Phase"):Connect(function()
		if nightState:GetAttribute("Phase") == "Night" then
			onNightStart()
		end
	end)
end

return LoadoutService
