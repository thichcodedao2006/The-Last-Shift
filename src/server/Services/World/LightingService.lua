--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service này kiểm soát các luồng ánh sáng có tính chung và đúng với mọi Player, thay vì từng Player có hiệu ứng ánh sáng riêng
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local LightingService = {}

LightingService.PowerChanged = Signal.new() :: Signal.Signal<number, boolean>

function LightingService.IsLit(pos: Vector3): boolean
	return true
end

function LightingService.SetPower(zone: number, on: boolean) end
function LightingService.Flicker(pos: Vector3, radius: number, sec: number) end
function LightingService.AddLight(pos: Vector3, radius: number, sec: number) end
function LightingService.SetRedLights(building: string, on: boolean) end

return LightingService