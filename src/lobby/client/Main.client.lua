--!strict
-- Bootstrap client: nạp controller theo Init rồi Start
type Controller = {
	Init: ((controllers: { [string]: any }) -> ())?,
	Start: (() -> ())?,
}

-- Script trong StarterPlayerScripts được chép vào PlayerScripts khi vào game,
-- nên script.Parent lúc chạy là PlayerScripts; Controllers đi kèm cùng chỗ đó.
local controllersFolder = (script.Parent :: Instance):WaitForChild("Controllers")

local controllers: { [string]: Controller } = {}
local order: { string } = {}

-- Controllers/<Cụm>/<Controller>: chỉ lấy ModuleScript là con trực tiếp của thư mục cụm
for _, category in controllersFolder:GetChildren() do
	for _, module in category:GetChildren() do
		if module:IsA("ModuleScript") then
			assert(controllers[module.Name] == nil, `[Main] Trùng tên controller: {module.Name}`)
			controllers[module.Name] = (require :: any)(module)
			table.insert(order, module.Name)
		end
	end
end
table.sort(order)

for _, name in order do
	local init = controllers[name].Init
	if init then
		local trace = ""
		local ok = xpcall(init, function(err: any)
			-- Hàm xử lý lỗi chạy ngay tại chỗ lỗi, nên traceback còn đủ stack của service
			trace = debug.traceback(tostring(err), 2)
		end, controllers)
		if not ok then
			error(`[Main] Init lỗi ở {name}:\n{trace}`, 0)
		end
	end
end

for _, name in order do
	local start = controllers[name].Start
	if start then
		task.spawn(start)
	end
end

print(`[Main] Client đã chạy bootstrap: {#order} controller`)