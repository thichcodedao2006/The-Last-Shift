--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service kiểm soát việc sử dụng và possess các Item
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local ItemService = {}

ItemService.Used = Signal.new() :: Signal.Signal<Player, string, Vector3> 

-- Đưa món đồ mà người chơi tương tác cho Player
function ItemService.Give(p: Player, id: string): boolean
	return false 
end

-- Kiểm tra nếu đang sở hữu món đồ
function ItemService.Has(p: Player, id: string): boolean
	return false
end

-- Sử dụng đồ đang có
function ItemService.Consume(p: Player, id: string): boolean
	return false 
end

return ItemService