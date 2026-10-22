--!strict
-- Class này biến thư mục Defs trong kia thành một Module Script cho phép các Service khác có thể require.
local TaskDefs = require(script.TaskDefs)

return {
	Tasks = TaskDefs.Tasks,          -- mọi task, tra theo mã: Defs.Tasks.SuaOngNuoc
	NightTasks = TaskDefs.ByNight,   -- danh sách mã task từng đêm, sắp từ dễ tới khó
	Items = require(script.ItemDefs),
	Events = require(script.EventDefs),
	Monsters = require(script.MonsterDefs),
	Roles = require(script.RoleDefs),
}