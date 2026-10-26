--!strict
local CollectionService = game:GetService("CollectionService")
local InteractionService = require(script.Parent.Parent.Player.InteractionService)
local DebugService = require(script.Parent.DebugService)

local InteractTest = {}

function InteractTest.Start()
	InteractionService.Register("TestNode", {
		HoldSeconds = 3,
		Text = "Thử giữ E",
		OnComplete = function(p, target)
			print(`[InteractTest] {p.Name} XONG ở {target.Name}`)
			if target:IsA("BasePart") then
				target.BrickColor = BrickColor.Random()
			end
		end,
		OnCancel = function(p, target, reason)
			print(`[InteractTest] {p.Name} HỦY ở {target.Name}: {reason}`)
		end,
	})

	-- /debug inode: đặt một node thử cách 5 stud trước mặt
	DebugService.Register("inode", function(p)
		local character = p.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root == nil then
			error("Chưa có nhân vật")
		end
		local part = Instance.new("Part")
		part.Name = "TestNode"
		part.Size = Vector3.new(2, 2, 2)
		part.Anchored = true
		part.CFrame = root.CFrame * CFrame.new(0, 0, -5)
		part.Parent = workspace
		CollectionService:AddTag(part, "TestNode")
	end)
end

return InteractTest