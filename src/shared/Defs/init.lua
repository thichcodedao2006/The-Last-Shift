--!strict
-- Class này biến thư mục Defs trong kia thành một Module Script cho phép các Service khác có thể require.
local TaskDefs = require(script.TaskDefs)

return {
	Tasks = TaskDefs.Tasks,          -- mẫu task, tra theo MauTask: Defs.Tasks.KhoaVoi
	TaskWarmup = TaskDefs.Warmup,    -- nhóm làm quen Đêm 1, luôn bốc 1 nhóm trong danh sách
	Items = require(script.ItemDefs),
	Events = require(script.EventDefs),
	Monsters = require(script.MonsterDefs),
	Roles = require(script.RoleDefs),
}