--!strict
local Input = require(script.Parent.Input)

local InputTest = {}

function InputTest.Start()
	local pressedAt: { [string]: number } = {}

	Input.Pressed:Connect(function(name)
		pressedAt[name] = os.clock()
		print(`[InputTest] Nhấn: {name}`)
	end)

	Input.Released:Connect(function(name)
		local held = os.clock() - (pressedAt[name] or os.clock())
		print(`[InputTest] Thả: {name} sau {string.format("%.2f", held)} giây`)
	end)
end

return InputTest