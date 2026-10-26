--!strict
local ServerScriptService = game:GetService("ServerScriptService")
local Validate = require(ServerScriptService.Util.Validate)
local DebugService = require(script.Parent.DebugService)

local ValidateTest = {}

function ValidateTest.Start()
	DebugService.Register("vtest", function(p)
		local character = p.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root == nil then
			error("Chưa có nhân vật")
		end
		local here = root.Position
		print("[ValidateTest] Near điểm cách 5 stud, giới hạn 8:", Validate.Near(p, here + Vector3.new(5, 0, 0), 8))
		print("[ValidateTest] Near điểm cách 9 stud, giới hạn 8 (dư 2):", Validate.Near(p, here + Vector3.new(9, 0, 0), 8))
		print("[ValidateTest] Near điểm cách 50 stud, giới hạn 8:", Validate.Near(p, here + Vector3.new(50, 0, 0), 8))
		print("[ValidateTest] Near chính Part thân mình:", Validate.Near(p, root, 1))
		print("[ValidateTest] Cooldown lần 1:", Validate.Cooldown(p, "test", 2))
		print("[ValidateTest] Cooldown lần 2 ngay sau:", Validate.Cooldown(p, "test", 2))
		task.wait(2.1)
		print("[ValidateTest] Cooldown sau 2,1 giây:", Validate.Cooldown(p, "test", 2))
		print("[ValidateTest] StateIs Alive:", Validate.StateIs(p, "Alive"))
		print("[ValidateTest] StateIs Hiding hoặc Downed:", Validate.StateIs(p, "Hiding", "Downed"))
	end)
end

return ValidateTest