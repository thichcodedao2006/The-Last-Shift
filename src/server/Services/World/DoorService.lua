--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service giữ luật của các cánh cửa.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Type = require(ReplicatedStorage.Shared.Types)

local DoorService = {}

DoorService.Changed = Signal.new() :: Signal.Signal<Instance, Type.DoorState> -- door, state

function DoorService.Close(door: Instance) end

function DoorService.IsClosed(door: Instance): boolean
	return false
end

function DoorService.Breach(door: Instance, sec: number) end
function DoorService.Unlock(door: Instance) end

return DoorService