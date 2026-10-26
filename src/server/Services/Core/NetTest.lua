--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)

local NetTest = {}

function NetTest.Start()
	local count = 0
	Net.OnServer("Sprint", function(p, on)
		count += 1
		print(`[NetTest] Sprint từ {p.Name}: {on} (gói hợp lệ thứ {count})`)
	end)
end

return NetTest