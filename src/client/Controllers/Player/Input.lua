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
	| "UseItem"
	| "Drop"
	| "TaskList"
	| "PagePrev"
	| "PageNext"
	| "NotebookClose"
	| "MinigameHit"
	| "MinigameExit"
	| "CursorToggle"
	| "Map"

-- Binding phím bấm, hiện chỉ tập trung vào phần điều khiển trên pc
local BINDINGS: { [Action]: { Enum.KeyCode } } = {
	Sprint = { Enum.KeyCode.LeftShift },
	Crouch = { Enum.KeyCode.C },
	Interact = { Enum.KeyCode.E },
	Flashlight = { Enum.KeyCode.F },
	Ping = { Enum.KeyCode.Z }, -- Q để dành cho thoát task / mini game
	Item1 = { Enum.KeyCode.One },
	Item2 = { Enum.KeyCode.Two },
	UseItem = { Enum.KeyCode.MouseLeftButton }, -- 1, 2 chọn ô đồ; chuột trái dùng món đang chọn (Player/Items)
	Drop = { Enum.KeyCode.G },
	TaskList = { Enum.KeyCode.J, Enum.KeyCode.R }, -- J, thêm R (Thành 02/12)
	MinigameHit = { Enum.KeyCode.Space }, -- bấm trong mini game (Canh nhịp); HUD tắt nhảy khi đang chơi
	MinigameExit = { Enum.KeyCode.Q }, -- thoát mini game, giữ tiến độ
	CursorToggle = { Enum.KeyCode.LeftControl, Enum.KeyCode.RightControl }, -- bấm Ctrl để thả / khoá chuột
	Map = { Enum.KeyCode.Tab }, -- bấm M hoặc Tab mở / gập sơ đồ (Presentation/Minimap); Ctrl trái → Tab 02/12
}

-- Phím khi sổ tay nhiệm vụ đang mở (Presentation/Notebook, sổ một trang nên Q/E chỉ bị chặn). Context này ưu tiên cao hơn và Sink, nên Q/E/J không tới
-- PlayerActions: E lật trang chứ không tương tác. Chỉ bật khi sổ mở (Input.SetNotebookOpen).
local NOTEBOOK_BINDINGS: { [Action]: { Enum.KeyCode } } = {
	PagePrev = { Enum.KeyCode.Q },
	PageNext = { Enum.KeyCode.E },
	NotebookClose = { Enum.KeyCode.J, Enum.KeyCode.R }, -- đóng bằng đúng phím mở
}
local NOTEBOOK_PRIORITY = 2000 -- PlayerActions để mặc định (1000)

local Input = {}

Input.Pressed = Signal.new() :: Signal.Signal<Action>
Input.Released = Signal.new() :: Signal.Signal<Action>

local context: InputContext
local notebookContext: InputContext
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

-- Tạo InputAction cho từng hành động của một context
local function addActions(target: InputContext, bindings: { [Action]: { Enum.KeyCode } })
	for name: Action, keys in bindings do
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
		action.Parent = target
		actions[name] = action
	end
end

function Input.Init(_controllers)
	context = Instance.new("InputContext")
	context.Name = "PlayerActions"
	addActions(context, BINDINGS)

	notebookContext = Instance.new("InputContext")
	notebookContext.Name = "Notebook"
	notebookContext.Priority = NOTEBOOK_PRIORITY
	notebookContext.Sink = true
	notebookContext.Enabled = false
	addActions(notebookContext, NOTEBOOK_BINDINGS)
end

function Input.Start()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false) -- tắt bảng người chơi của Roblox (Tab dùng mở sơ đồ)
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	context.Parent = playerGui
	notebookContext.Parent = playerGui
end

-- API cho controller khác

-- Hành động này có đang được giữ không
function Input.IsDown(name: Action): boolean
	return down[name] == true
end

-- Sổ tay nhiệm vụ mở/đóng: bật context Notebook (Q/E lật trang, J đóng; E không tương tác).
-- Phím đang giữ ở PlayerActions mà bị context mới chặn thì coi như đã thả, để không kẹt (vd đang giữ E).
function Input.SetNotebookOpen(open: boolean)
	if notebookContext.Enabled == open then
		return
	end
	notebookContext.Enabled = open
	-- Chỉ thả hành động dùng chung phím với context kia (E, J); Shift, WASD… vẫn giữ nguyên
	local function sharesKey(keys: { Enum.KeyCode }, other: { [Action]: { Enum.KeyCode } }): boolean
		for _, otherKeys in other do
			for _, key in keys do
				if table.find(otherKeys, key) then
					return true
				end
			end
		end
		return false
	end
	for name: Action, keys in BINDINGS do
		if down[name] and sharesKey(keys, NOTEBOOK_BINDINGS) then
			onReleased(name)
		end
	end
	for name: Action, keys in NOTEBOOK_BINDINGS do
		if down[name] and sharesKey(keys, BINDINGS) then
			onReleased(name)
		end
	end
end

-- Chạm một cái trên giao diện (ô đồ, nút Use, Exit…): phát Pressed rồi Released ngay.
-- Dùng cho nút tự ẩn khi bấm: không để hành động kẹt ở trạng thái đang giữ như BindButton có thể gặp
function Input.Tap(name: Action)
	if down[name] then
		return
	end
	onPressed(name)
	onReleased(name)
end

-- Bật / nhả một hành động bằng code (nút Run kiểu bật tắt trên mobile): như nhấn giữ rồi thả phím
function Input.Hold(name: Action, on: boolean)
	if on then
		onPressed(name)
	else
		onReleased(name)
	end
end

-- Gắn một nút trên màn hình (mobile) vào hành động, dùng ở B1.3
function Input.BindButton(name: Action, button: GuiButton)
	local binding = Instance.new("InputBinding")
	binding.UIButton = button
	binding.Parent = actions[name]
end

return Input