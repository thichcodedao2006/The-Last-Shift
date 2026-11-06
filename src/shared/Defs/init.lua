--!strict
-- Class này biến thư mục Defs trong kia thành một Module Script cho phép các Service khác có thể require.
local TaskDefs = require(script.TaskDefs)

return {
	Tasks = TaskDefs.Tasks,          -- mọi task, tra theo mã: Defs.Tasks.SuaOngNuoc
	NightTasks = TaskDefs.ByNight,   -- danh sách mã task từng đêm, sắp từ dễ tới khó
	TaskTemplates = TaskDefs.Templates,       -- mẫu task (Kế hoạch random task): tên, chính/phụ, số vật mỗi bước, toà ứng viên
	NightTemplates = TaskDefs.NightTemplates, -- mẫu được bốc theo đêm
	Buildings = TaskDefs.Buildings,           -- tên toà hiện trên HUD, tra theo mã toà
	Items = require(script.ItemDefs),
	Events = require(script.EventDefs),
	Monsters = require(script.MonsterDefs),
	Roles = require(script.RoleDefs),
}