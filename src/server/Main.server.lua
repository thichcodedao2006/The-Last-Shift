-- Bootstrap server: nạp mọi service trong Services theo Init rồi Start
local services = {}
for _, module in script.Parent.Services:GetDescendants() do
	if module:IsA("ModuleScript") then
		services[module.Name] = require(module)
	end
end

for _, service in services do
	if service.Init then
		service.Init(services)
	end
end

for _, service in services do
	if service.Start then
		task.spawn(service.Start)
	end
end

print("[Main] Server đã chạy bootstrap")