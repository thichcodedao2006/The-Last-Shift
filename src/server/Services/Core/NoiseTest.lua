--!strict
local NoiseService = require(script.Parent.Parent.World.NoiseService)

local NoiseTest = {}

function NoiseTest.Start()
	NoiseService.Heard:Connect(function(pos, radius, source)
		print(`[NoiseTest] {source} bán kính {radius} tại {math.floor(pos.X)}, {math.floor(pos.Z)}`)
	end)
end

return NoiseTest