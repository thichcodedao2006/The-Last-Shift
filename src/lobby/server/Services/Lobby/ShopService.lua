--!strict
-- Cửa hàng ở lobby (Tiến 18/12). Quầy là Workspace.Lobby.TrungTam.QuayMuaDo, điểm bấm là part DiemMuaDo:
-- server gắn ProximityPrompt "Shop" lúc chạy (không cần sửa map), client bấm thì mở bảng mua (ShopController).
-- Mua: trừ Money, bỏ mã món vào PlayerData.Loadout (tối đa Config.Items.Slots món).
-- Trả: bỏ món khỏi Loadout, hoàn đủ tiền. Đồ trong Loadout được phát vào ô đồ lúc bắt đầu đêm (LoadoutService bên Map).
-- Mọi kiểm tra ở server: món có giá, đủ tiền, túi còn chỗ, đứng gần quầy. Kết quả báo bằng LobbyNotice.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local ItemDefs = require(ReplicatedStorage.Shared.Defs.ItemDefs)
local Net = require(ReplicatedStorage.Shared.Net)
local PlayerData = require(ReplicatedStorage.Shared.PlayerData)

local PROMPT_DISTANCE = 10

local ShopService = {}

local spot: BasePart? = nil

local function notice(p: Player, text: string)
	Net.FireClient("LobbyNotice", p, text)
end

local function nearCounter(p: Player): boolean
	if spot == nil then
		return false
	end
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and (root.Position - (spot :: BasePart).Position).Magnitude <= Config.Shop.CounterRange
end

local function nameOf(id: string): string
	local def = ItemDefs[id]
	return if def then def.Name else id
end

local function buy(p: Player, id: string)
	local price = Config.Items.Price[id]
	if price == nil or ItemDefs[id] == nil then
		return
	end
	if not nearCounter(p) then
		notice(p, "Walk up to the shop counter first.")
		return
	end
	local data = PlayerData.Get(p)
	if data == nil then
		notice(p, "Your data is still loading. Try again in a moment.")
		return
	end
	if #data.Loadout >= Config.Items.Slots then
		notice(p, `You can only carry {Config.Items.Slots} items. Return one first.`)
		return
	end
	if data.Money < price then
		notice(p, `Not enough money: {nameOf(id)} costs ${price}.`)
		return
	end
	PlayerData.Update(p, function(d)
		d.Money -= price
		table.insert(d.Loadout, id)
	end)
	notice(p, `Bought {nameOf(id)} (-${price}). It will be in your bag next night.`)
end

local function giveBack(p: Player, id: string)
	local price = Config.Items.Price[id]
	if price == nil then
		return
	end
	if not nearCounter(p) then
		notice(p, "Walk up to the shop counter first.")
		return
	end
	local data = PlayerData.Get(p)
	if data == nil or table.find(data.Loadout, id) == nil then
		return
	end
	PlayerData.Update(p, function(d)
		local index = table.find(d.Loadout, id)
		if index then
			table.remove(d.Loadout, index)
			d.Money += price
		end
	end)
	notice(p, `Returned {nameOf(id)} (+${price}).`)
end

local function setupCounter()
	local lobby = workspace:FindFirstChild("Lobby")
	local center = lobby and lobby:FindFirstChild("TrungTam")
	local counter = center and center:FindFirstChild("QuayMuaDo")
	local part = counter and counter:FindFirstChild("DiemMuaDo")
	if part == nil or not part:IsA("BasePart") then
		warn("[ShopService] Không thấy Workspace.Lobby.TrungTam.QuayMuaDo.DiemMuaDo: cửa hàng tắt")
		return
	end
	spot = part
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ShopPrompt"
	prompt.ActionText = "Shop"
	prompt.ObjectText = "Supply counter"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = PROMPT_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
end

function ShopService.Start()
	setupCounter()
	Net.OnServer("ShopBuy", buy)
	Net.OnServer("ShopReturn", giveBack)
end

return ShopService
