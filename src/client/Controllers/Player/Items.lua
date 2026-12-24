--!strict
-- Controllers/Player/Items: chọn và dùng đồ.
--   1, 2: chọn ô đồ (bấm lại ô đang chọn thì bỏ chọn). Chuột trái: dùng món ở ô đang chọn.
--   G: thả món ở ô đang chọn xuống trước mặt. Ô đèn pin (F) không chọn và không thả được.
--   Ô đang chọn hết đồ (đã dùng hoặc đã thả) thì tự bỏ chọn.
-- Ô đang chọn chỉ có ở client (HUD đọc qua Items.Selected, Items.SelectionChanged); server chỉ nhận
-- UseItem(ô), DropItem(ô) rồi tự kiểm tra (ItemService). Nhặt đồ đi qua bấm E (Interaction).
-- Đổi ô chọn thì báo SelectItem(ô, 0 = bỏ chọn): server gắn món đó vào tay phải cho mọi người thấy (Nam 16/12).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Input = require(script.Parent.Input)
local Cursor = require(script.Parent.Cursor)

local Items = {}

-- ô mới (1, 2) hoặc nil khi bỏ chọn
Items.SelectionChanged = Signal.new() :: Signal.Signal<number?>

local player = Players.LocalPlayer
local selected: number? = nil

local function has(slot: number): boolean
	local value = player:GetAttribute(`Item{slot}`)
	return type(value) == "string" and value ~= ""
end

local function select(slot: number?)
	if selected == slot then
		return
	end
	selected = slot
	Net.Fire("SelectItem", slot or 0)
	Items.SelectionChanged:Fire(slot)
end

-- Ô đang chọn, hoặc nil
function Items.Selected(): number?
	return selected
end

-- Ô đang chọn có đồ không (HUD hiện gợi ý dùng / bỏ)
function Items.SelectedHasItem(): boolean
	return selected ~= nil and has(selected)
end

-- Đang giữ E, đang mở mini game hay UI thả chuột thì chuột trái không dùng đồ
local function busy(): boolean
	local interacting = player:GetAttribute("InteractId")
	return Cursor.IsFree() or (typeof(interacting) == "string" and interacting ~= "")
end

function Items.Start()
	Input.Pressed:Connect(function(action)
		if action == "Item1" or action == "Item2" then
			local slot = if action == "Item1" then 1 else 2
			if player:GetAttribute("CarryBall") == true then
				Net.Fire("BallAction", false) -- tay phải đang cầm bóng rổ: thả bóng rồi mới cầm đồ
			end
			select(if selected == slot then nil else slot)
		elseif action == "UseItem" then
			local slot = selected
			if slot and has(slot) and not busy() then
				Net.Fire("UseItem", slot)
			end
		elseif action == "Drop" then
			local slot = selected
			if slot and has(slot) then
				Net.Fire("DropItem", slot)
			end
		end
	end)

	-- Món ở ô đang chọn đã dùng hoặc đã thả: bỏ chọn, tắt viền trên HUD
	for slot = 1, 2 do
		player:GetAttributeChangedSignal(`Item{slot}`):Connect(function()
			if selected == slot and not has(slot) then
				select(nil)
			end
		end)
	end

	-- Nhặt bóng rổ (World/BasketballService): tay phải cầm bóng nên cất món đang cầm
	player:GetAttributeChangedSignal("CarryBall"):Connect(function()
		if player:GetAttribute("CarryBall") == true then
			select(nil)
		end
	end)

	-- Hồi sinh thì bỏ chọn cho khớp HUD
	player.CharacterAdded:Connect(function()
		select(nil)
	end)
end

return Items
