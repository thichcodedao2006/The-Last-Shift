--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service kiểm soát luật chơi của việc đi trốn
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local HidingService = {}

HidingService.Changed = Signal.new() :: Signal.Signal<Player, boolean> 

function HidingService.IsHidden(p: Player): boolean
	return false
end

-- Trả về vị trí chỗ trốn mà player đang trốn
function HidingService.SpotKind(p: Player): string?
	return nil
end

function HidingService.Eject(p: Player) end

return HidingService