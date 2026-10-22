--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local PingService = {}

-- Một Signal Ping phát ra sẽ phóng tia để chỉ vị trí cho mọi người biết (Vector3 position)
PingService.Pinged = Signal.new() :: Signal.Signal<Player, string, Vector3> 

return PingService