--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service sử dụng kiểm soát âm thanh chung (tất cả người chơi đều nghe, giữa quái với nhau, ...)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local NoiseService = {}

NoiseService.Heard = Signal.new() :: Signal.Signal<Vector3, number, string>

function NoiseService.Emit(pos: Vector3, radius: number, source: string)
	NoiseService.Heard:Fire(pos, radius, source)
end

return NoiseService