--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service này sử dụng để kiểm soát các task trong đêm
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local TaskService = {}

TaskService.StepDone = Signal.new() :: Signal.Signal<string, number, Player>       -- taskId, bước, người làm (đề xuất)
TaskService.TaskDone = Signal.new() :: Signal.Signal<string, Player, { Player }>   -- taskId, finisher, helpers

function TaskService.Progress(): (number, number, number)
	return 0, 0, 0 -- đã xong, tối thiểu, tổng (đề xuất)
end

return TaskService