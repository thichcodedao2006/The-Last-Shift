--!strict
-- Đây là Controller duy nhất nhận Input từ bàn phím
-- Các Controller khác nhận thông tin qua Signal chứ không biết đã dùng phím nào
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Signal = require(ReplicatedStorage.Shared.Util.Signal)

export type Action =
	"Sprint"
	| "Crouch"
	| "Interact"
	| "Flashlight"
	| "Ping"
	| "Item1"
	| "Item2"
	| "Drop"
	| "TaskList"
	| "MinigameHit"
	| "MinigameExit"

-- Binding phím bấm, hiện chỉ tập trung vào phần điều khiển trên pc
local BINDINGS: { [Action]: { Enum.KeyCode } } = {
	Sprint = { Enum.KeyCode.LeftShift },
	Crouch = { Enum.KeyCode.C },
	Interact = { Enum.KeyCode.E },
	Flashlight = { Enum.KeyCode.F },
	Ping = { Enum.KeyCode.Z }, -- Q để dành cho thoát task / mini game
	Item1 = { Enum.KeyCode.One },
	Item2 = { Enum.KeyCode.Two },
	Drop = { Enum.KeyCode.G },
	TaskList = {Enum.KeyCode.J},
	MinigameHit = { Enum.KeyCode.Space }, -- bấm trong mini game (Canh nhịp); HUD tắt nhảy khi đang chơi
	MinigameExit = { Enum.KeyCode.Q }, -- thoát mini game, giữ tiến độ
}

local Input = {}

Input.Pressed = Signal.new() :: Signal.Signal<Action>
Input.Released = Signal.new() :: Signal.Signal<Action>

local context: InputContext
local actions: { [Action]: InputAction } = {}
local down: { [Action]: boolean } = {}

local function onPressed(name: Action)
	if UserInputService:GetFocusedTextBox() then
		return
	end
	if down[name] then
		return
	end
	down[name] = true
	Input.Pressed:Fire(name)
end

local function onReleased(name: Action)
	if not down[name] then
		return
	end
	down[name] = false
	Input.Released:Fire(name)
end

function Input.Init(_controllers)
	context = Instance.new("InputContext")
	context.Name = "PlayerActions"

	for name: Action, keys in BINDINGS do
		local action = Instance.new("InputAction")
		action.Name = name
		-- Kiểu mặc định của InputAction là Bool: nhấn là bật, thả là tắt
		for _, key in keys do
			local binding = Instance.new("InputBinding")
			binding.KeyCode = key
			binding.Parent = action
		end
		action.Pressed:Connect(function()
			onPressed(name)
		end)
		action.Released:Connect(function()
			onReleased(name)
		end)
		action.Parent = context
		actions[name] = action
	end
end

function Input.Start()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	context.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

-- API cho controller khác

-- Hành động này có đang được giữ không
function Input.IsDown(name: Action): boolean
	return down[name] == true
end

-- Gắn một nút trên màn hình (mobile) vào hành động, dùng ở B1.3
function Input.BindButton(name: Action, button: GuiButton)
	local binding = Instance.new("InputBinding")
	binding.UIButton = button
	binding.Parent = actions[name]
end

return Input