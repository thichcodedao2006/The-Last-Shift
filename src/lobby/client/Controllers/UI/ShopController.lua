--!strict
-- Bảng cửa hàng ở lobby (Tiến 18/12). Bấm E ở quầy (ProximityPrompt "ShopPrompt" do ShopService gắn) thì mở.
-- Bảng dựng bằng code, cùng tông đen vàng với LobbyHud; Tâm muốn làm đẹp thì dựng lại trong StarterGui và đổi bind().
-- Trái: 8 món kèm giá, nút BUY. Phải: túi mang theo (2 ô) đọc attribute Loadout, nút RETURN hoàn tiền.
-- Client chỉ gửi ShopBuy / ShopReturn; server kiểm tiền, chỗ, khoảng cách và báo bằng LobbyNotice.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local ItemDefs = require(ReplicatedStorage.Shared.Defs.ItemDefs)
local Net = require(ReplicatedStorage.Shared.Net)

local YELLOW = Color3.fromRGB(255, 204, 0)
local BLACK = Color3.fromRGB(0, 0, 0)
local DARK = Color3.fromRGB(20, 20, 20)
local GREY = Color3.fromRGB(150, 150, 150)
local WHITE = Color3.fromRGB(235, 235, 235)
local FONT = Enum.Font.GothamBold
local CLOSE_DISTANCE = 16 -- đi xa quầy hơn bấy nhiêu stud thì tự đóng
local ORDER =
	{ "ChaiThuyTinh", "PinDuPhong", "NuocTangLuc", "BangCoChan", "ChiaVanNang", "BangGac", "PhaoSang", "PhaoChuot" }

local ShopController = {}

local player = Players.LocalPlayer

local gui: ScreenGui = nil :: any
local moneyLabel: TextLabel = nil :: any
local buyButtons: { [string]: TextButton } = {}
local slotLabels: { TextLabel } = {}
local slotButtons: { TextButton } = {}
local openAt: BasePart? = nil

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(
	parent: Instance,
	text: string,
	size: UDim2,
	pos: UDim2,
	textSize: number,
	color: Color3?
): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = FONT
	l.Text = text
	l.TextSize = textSize
	l.TextColor3 = color or WHITE
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Size = size
	l.Position = pos
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, size: UDim2, pos: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = YELLOW
	b.TextColor3 = BLACK
	b.Font = FONT
	b.TextSize = 16
	b.Text = text
	b.Size = size
	b.Position = pos
	b.Parent = parent
	corner(b, 6)
	return b
end

local function loadout(): { string }
	local raw = player:GetAttribute("Loadout")
	local list = {}
	if typeof(raw) == "string" then
		for id in string.gmatch(raw, "[^,]+") do
			table.insert(list, id)
		end
	end
	return list
end

local function refresh()
	if gui == nil then
		return
	end
	local money = tonumber(player:GetAttribute("Money")) or 0
	moneyLabel.Text = `Money: ${money}`
	local bag = loadout()
	local full = #bag >= Config.Items.Slots
	for id, b in buyButtons do
		local price = Config.Items.Price[id] or 0
		local ok = not full and money >= price
		b.BackgroundColor3 = if ok then YELLOW else GREY
		b.Text = if full then "BAG FULL" else "BUY"
	end
	for i = 1, Config.Items.Slots do
		local id = bag[i]
		local def = if id then ItemDefs[id] else nil
		slotLabels[i].Text = if def then `{def.Name}  (${Config.Items.Price[id] or 0})` else "Empty"
		slotLabels[i].TextColor3 = if def then WHITE else GREY
		slotButtons[i].Visible = id ~= nil
	end
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "ShopUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 10
	gui.Enabled = false

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromOffset(640, 440)
	panel.BackgroundColor3 = DARK
	panel.BackgroundTransparency = 0.05
	panel.Parent = gui
	corner(panel, 10)
	local stroke = Instance.new("UIStroke")
	stroke.Color = YELLOW
	stroke.Thickness = 2
	stroke.Parent = panel

	label(panel, "SUPPLY COUNTER", UDim2.fromOffset(300, 30), UDim2.fromOffset(20, 14), 24, YELLOW)
	moneyLabel = label(panel, "Money: $0", UDim2.fromOffset(200, 30), UDim2.fromOffset(330, 14), 20)
	local close = button(panel, "X", UDim2.fromOffset(34, 30), UDim2.fromOffset(590, 14))
	close.Activated:Connect(function()
		ShopController.Close()
	end)

	-- Danh sách món
	for i, id in ORDER do
		local def = ItemDefs[id]
		local price = Config.Items.Price[id]
		if def and price then
			local y = 56 + (i - 1) * 44
			local row = Instance.new("Frame")
			row.BackgroundColor3 = BLACK
			row.Size = UDim2.fromOffset(370, 38)
			row.Position = UDim2.fromOffset(20, y)
			row.Parent = panel
			corner(row, 6)
			label(row, def.Name, UDim2.fromOffset(200, 38), UDim2.fromOffset(12, 0), 17)
			label(row, `${price}`, UDim2.fromOffset(60, 38), UDim2.fromOffset(210, 0), 17, YELLOW)
			local b = button(row, "BUY", UDim2.fromOffset(86, 28), UDim2.fromOffset(276, 5))
			b.Activated:Connect(function()
				Net.Fire("ShopBuy", id)
			end)
			buyButtons[id] = b
		end
	end

	-- Túi mang theo
	label(panel, "TAKE TO NEXT NIGHT", UDim2.fromOffset(220, 24), UDim2.fromOffset(410, 56), 16, YELLOW)
	for i = 1, Config.Items.Slots do
		local y = 86 + (i - 1) * 80
		local slot = Instance.new("Frame")
		slot.BackgroundColor3 = BLACK
		slot.Size = UDim2.fromOffset(210, 70)
		slot.Position = UDim2.fromOffset(410, y)
		slot.Parent = panel
		corner(slot, 6)
		slotLabels[i] = label(slot, "Empty", UDim2.fromOffset(196, 30), UDim2.fromOffset(10, 4), 15)
		local r = button(slot, "RETURN", UDim2.fromOffset(90, 26), UDim2.fromOffset(10, 38))
		r.Activated:Connect(function()
			local id = loadout()[i]
			if id then
				Net.Fire("ShopReturn", id)
			end
		end)
		slotButtons[i] = r
	end
	local note = label(
		panel,
		"Items are put in your bag when the next night starts. They do not come back after the night.",
		UDim2.fromOffset(210, 100),
		UDim2.fromOffset(410, 260),
		13,
		GREY
	)
	note.TextWrapped = true
	note.TextYAlignment = Enum.TextYAlignment.Top

	gui.Parent = player:WaitForChild("PlayerGui")
end

function ShopController.Open(at: BasePart)
	openAt = at
	refresh()
	gui.Enabled = true
end

function ShopController.Close()
	openAt = nil
	gui.Enabled = false
end

function ShopController.Start()
	build()
	player:GetAttributeChangedSignal("Money"):Connect(refresh)
	player:GetAttributeChangedSignal("Loadout"):Connect(refresh)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		local part = prompt.Parent
		if prompt.Name == "ShopPrompt" and part and part:IsA("BasePart") then
			ShopController.Open(part)
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and gui.Enabled and input.KeyCode == Enum.KeyCode.Escape then
			ShopController.Close()
		end
	end)
	-- Đi xa quầy thì đóng
	RunService.Heartbeat:Connect(function()
		local at = openAt
		if at == nil then
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root == nil or (root.Position - at.Position).Magnitude > CLOSE_DISTANCE then
			ShopController.Close()
		end
	end)
end

return ShopController
