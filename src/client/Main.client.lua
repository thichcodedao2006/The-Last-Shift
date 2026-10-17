-- Bootstrap client: nạp mọi controller trong Controllers theo Init rồi Start
local controllers = {}
for _, module in script.Parent.Controllers:GetDescendants() do
	if module:IsA("ModuleScript") then
		controllers[module.Name] = require(module)
	end
end

for _, controller in controllers do
	if controller.Init then
		controller.Init(controllers)
	end
end

for _, controller in controllers do
	if controller.Start then
		task.spawn(controller.Start)
	end
end

print("[Main] Client đã chạy bootstrap")