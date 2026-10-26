--!strict
-- Bootstrap server: nạp service theo Init rồi Start
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Net phải có trước mọi service: lần require đầu ở server sẽ tạo các Remote
require(ReplicatedStorage.Shared.Net)

type Service = {
	Init: ((services: { [string]: any }) -> ())?,
	Start: (() -> ())?,
}

local servicesFolder = (script.Parent :: Instance):WaitForChild("Services")

local services: { [string]: Service } = {}
local order: { string } = {}

-- Services/<Cụm>/<Service>: chỉ lấy ModuleScript là con trực tiếp của thư mục cụm
for _, category in servicesFolder:GetChildren() do
	for _, module in category:GetChildren() do
		if module:IsA("ModuleScript") then
			assert(services[module.Name] == nil, `[Main] Trùng tên service: {module.Name}`)
			services[module.Name] = (require :: any)(module)
			table.insert(order, module.Name)
		end
	end
end
table.sort(order)

for _, name in order do
	local init = services[name].Init
	if init then
		local trace = ""
		local ok = xpcall(init, function(err: any)
			-- Hàm xử lý lỗi chạy ngay tại chỗ lỗi, nên traceback còn đủ stack của service
			trace = debug.traceback(tostring(err), 2)
		end, services)
		if not ok then
			error(`[Main] Init lỗi ở {name}:\n{trace}`, 0)
		end
	end
end

for _, name in order do
	local start = services[name].Start
	if start then
		task.spawn(start)
	end
end

print(`[Main] Server đã chạy bootstrap: {#order} service`)