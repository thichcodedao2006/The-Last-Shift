--!strict
-- Controllers/Debug/AttributeViewer (cụm K1 Nền tảng, phía client)
-- Bảng xem Attribute (docs/contracts.md bảng 4.2) để debug, giống Inspector của Unity lúc Play.
--
-- Dùng trong game: gõ "/attr" vào chat để mở hoặc đóng bảng.
--   Menu 1: chọn "Đêm" (NightState) hoặc một người chơi.
--   Menu 2: Attribute của mục đã chọn, tự cập nhật; bấm "← Quay lại" để về menu 1.
-- Chỉ hiện trong Studio hoặc với UserId có trong Config.Dev.Admins.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage.Shared.Config)
local Trove = require(ReplicatedStorage.Shared.Util.Trove)

local AttributeViewer = {}

local CHAT_ALIAS = "/attr"

-- Theo docs/contracts.md bảng 4.2. Hợp đồng đổi thì sửa 2 danh sách này.
local PLAYER_ATTRIBUTES = {
	"State",
	"Sanity",
	"MaxSanity",
	"DownedUntil",
	"Stamina",
	"Battery",
	"FlashlightOn",
	"Item1",
	"Item2",
	"Role",
	"InSafeZone",
	"NoiseLevel",
	"ChasedBy",
	"ShadeGaze",
}
local NIGHT_ATTRIBUTES = {
	"Night",
	"Clock",
	"Locked",
	"Alarm",
	"TasksDone",
	"TasksMin",
	"TasksTotal",
	"Event",
	"GateOpenUntil",
	"Phase",
	"Result",
	"ResultReason",
	"PowerOut",
	"DarkZone",
}
-- Attribute lưu giờ server: hiện thêm số giây còn lại
local TIMESTAMP_ATTRIBUTES: { [string]: boolean } = { DownedUntil = true, GateOpenUntil = true }

-- Giao diện (chỉ dùng cho bảng debug)
local PANEL_SIZE = UDim2.fromOffset(300, 380)
local ROW_HEIGHT = 22
local BUTTON_HEIGHT = 40
local AVATAR_SIZE = 32
local FONT = Enum.Font.BuilderSans
local BG_COLOR = Color3.fromRGB(20, 20, 24)
local BUTTON_COLOR = Color3.fromRGB(45, 45, 55)
local TEXT_COLOR = Color3.fromRGB(235, 235, 235)
local DIM_COLOR = Color3.fromRGB(150, 150, 160)
local REFRESH_SECONDS = 0.5 -- nhịp cập nhật số giây còn lại

local localPlayer = Players.LocalPlayer
local gui: ScreenGui
local playerMenu: ScrollingFrame -- menu 1
local attributeMenu: Frame -- menu 2
local attributeTitle: TextLabel
local attributeList: ScrollingFrame
local listTrove = Trove.new() -- các nút của menu 1
local viewTrove = Trove.new() -- dòng và connection của menu 2, dọn khi quay lại
local valueLabels: { [string]: TextLabel } = {}
local target: Instance? = nil -- Player hoặc NightState đang xem

local function isAllowed(): boolean
	if RunService:IsStudio() then
		return true
	end
	return table.find(Config.Dev.Admins, localPlayer.UserId) ~= nil
end

-- Định dạng giá trị: số thô, kèm dạng dễ đọc trong ngoặc cho giờ game và giờ server
local function formatValue(name: string, value: any): string
	if value == nil then
		return "—"
	end
	if type(value) == "number" then
		local text = if value == math.floor(value) then tostring(value) else string.format("%.2f", value)
		if name == "Clock" then
			return string.format("%s (%02d:%02d)", text, value // 60, math.floor(value % 60))
		elseif TIMESTAMP_ATTRIBUTES[name] then
			local left = value - workspace:GetServerTimeNow()
			return if left > 0 then `{text} (còn {math.ceil(left)}s)` else `{text} (đã qua)`
		end
		return text
	end
	if value == "" then
		return '""'
	end
	return tostring(value)
end

-- Tạo UI bằng code: Rojo chỉ đồng bộ code, UI dựng tay trong Studio không vào Git

local function makeLabel(parent: Instance, text: string, size: UDim2, color: Color3?): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = size
	label.Font = FONT
	label.TextSize = 15
	label.TextColor3 = color or TEXT_COLOR
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Text = text
	label.Parent = parent
	return label
end

local function makeButton(parent: Instance, text: string, order: number, onClick: () -> ()): TextButton
	local button = Instance.new("TextButton")
	button.Size = UDim2.new(1, -6, 0, BUTTON_HEIGHT)
	button.BackgroundColor3 = BUTTON_COLOR
	button.BorderSizePixel = 0
	button.Font = FONT
	button.TextSize = 15
	button.TextColor3 = TEXT_COLOR
	button.TextXAlignment = Enum.TextXAlignment.Left
	button.TextTruncate = Enum.TextTruncate.AtEnd
	button.Text = text
	button.LayoutOrder = order
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = button
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 10)
	padding.Parent = button
	-- Activated chạy với chuột, chạm màn hình và tay cầm
	button.Activated:Connect(onClick)
	button.Parent = parent
	return button
end

-- Danh sách cuộn, các con xếp dọc (giống VerticalLayoutGroup + ScrollRect của Unity)
local function makeList(parent: Instance, position: UDim2, size: UDim2): ScrollingFrame
	local list = Instance.new("ScrollingFrame")
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Position = position
	list.Size = size
	list.CanvasSize = UDim2.new()
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.ScrollBarThickness = 4
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	list.Parent = parent
	return list
end

-- Menu 2

local function updateRow(name: string)
	local label = valueLabels[name]
	if label then
		label.Text = formatValue(name, if target then target:GetAttribute(name) else nil)
	end
end

local function showPlayerMenu()
	viewTrove:Clean()
	table.clear(valueLabels)
	target = nil
	attributeMenu.Visible = false
	playerMenu.Visible = true
end

local function showAttributes(newTarget: Instance?, title: string, names: { string })
	viewTrove:Clean()
	table.clear(valueLabels)
	target = newTarget
	attributeTitle.Text = title

	for i, name in names do
		local row = Instance.new("Frame")
		row.BackgroundTransparency = 1
		row.Size = UDim2.new(1, -6, 0, ROW_HEIGHT)
		row.LayoutOrder = i
		makeLabel(row, name, UDim2.fromScale(0.45, 1), DIM_COLOR)
		local value = makeLabel(row, "", UDim2.fromScale(0.55, 1))
		value.Position = UDim2.fromScale(0.45, 0)
		valueLabels[name] = value
		row.Parent = attributeList
		viewTrove:Add(row)
		updateRow(name)
	end

	if newTarget then
		-- AttributeChanged báo mọi Attribute đổi trên object, kèm tên Attribute
		viewTrove:Add(newTarget.AttributeChanged:Connect(updateRow))
		-- Người chơi rời game thì quay về menu 1
		viewTrove:Add(newTarget.AncestryChanged:Connect(function()
			if newTarget.Parent == nil then
				showPlayerMenu()
			end
		end))
	end

	playerMenu.Visible = false
	attributeMenu.Visible = true
end

-- Menu 1

local function rebuildPlayerMenu(leaving: Player?)
	listTrove:Clean()

	listTrove:Add(makeButton(playerMenu, "Đêm (NightState)", 0, function()
		local nightState = ReplicatedStorage:FindFirstChild("NightState")
		showAttributes(nightState, if nightState then "Đêm" else "Đêm (chưa có NightState)", NIGHT_ATTRIBUTES)
	end))

	local players = Players:GetPlayers()
	table.sort(players, function(a, b)
		return a.Name < b.Name
	end)
	for i, p in players do
		if p == leaving then
			continue
		end
		local button = makeButton(playerMenu, `{p.DisplayName} (@{p.Name})`, i, function()
			showAttributes(p, p.DisplayName, PLAYER_ATTRIBUTES)
		end)
		local padding = button:FindFirstChildOfClass("UIPadding")
		if padding then
			padding.PaddingLeft = UDim.new(0, AVATAR_SIZE + 16)
		end

		local avatar = Instance.new("ImageLabel")
		avatar.BackgroundTransparency = 1
		avatar.AnchorPoint = Vector2.new(0, 0.5)
		avatar.Position = UDim2.new(0, -(AVATAR_SIZE + 8), 0.5, 0) -- lùi ra khỏi phần padding
		avatar.Size = UDim2.fromOffset(AVATAR_SIZE, AVATAR_SIZE)
		avatar.Parent = button
		-- Lấy ảnh đại diện từ web, có thể chậm hoặc lỗi (người chơi giả trong Studio) nên chạy riêng
		task.spawn(function()
			local ok, image = pcall(function()
				return Players:GetUserThumbnailAsync(p.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
			end)
			if ok and avatar.Parent then
				avatar.Image = image
			end
		end)

		listTrove:Add(button)
	end
end

local function buildGui()
	gui = Instance.new("ScreenGui")
	gui.Name = "AttributeViewer"
	gui.ResetOnSpawn = false -- không mất bảng khi nhân vật chết
	gui.Enabled = false -- mặc định ẩn
	gui.DisplayOrder = 100

	local panel = Instance.new("Frame")
	panel.AnchorPoint = Vector2.new(1, 0)
	panel.Position = UDim2.new(1, -16, 0, 80)
	panel.Size = PANEL_SIZE
	panel.BackgroundColor3 = BG_COLOR
	panel.BackgroundTransparency = 0.15
	panel.BorderSizePixel = 0
	panel.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = panel

	local header = makeLabel(panel, `Attribute   ({CHAT_ALIAS} để đóng)`, UDim2.new(1, -16, 0, 28), DIM_COLOR)
	header.Position = UDim2.fromOffset(8, 4)

	playerMenu = makeList(panel, UDim2.fromOffset(8, 36), UDim2.new(1, -16, 1, -44))

	attributeMenu = Instance.new("Frame")
	attributeMenu.BackgroundTransparency = 1
	attributeMenu.Position = UDim2.fromOffset(8, 36)
	attributeMenu.Size = UDim2.new(1, -16, 1, -44)
	attributeMenu.Visible = false
	attributeMenu.Parent = panel

	local back = makeButton(attributeMenu, "← Quay lại", 0, showPlayerMenu)
	back.Size = UDim2.fromOffset(100, 28)
	back.TextXAlignment = Enum.TextXAlignment.Center
	attributeTitle = makeLabel(attributeMenu, "", UDim2.new(1, -110, 0, 28))
	attributeTitle.Position = UDim2.fromOffset(110, 0)
	attributeList = makeList(attributeMenu, UDim2.fromOffset(0, 36), UDim2.new(1, 0, 1, -36))

	gui.Parent = localPlayer:WaitForChild("PlayerGui")
end

function AttributeViewer.Start()
	if not isAllowed() then
		return
	end

	buildGui()
	rebuildPlayerMenu()
	Players.PlayerAdded:Connect(function()
		rebuildPlayerMenu()
	end)
	Players.PlayerRemoving:Connect(rebuildPlayerMenu)

	-- Lệnh chat tạo trên client: chỉ máy này bắt "/attr", không gửi lên server
	local command = Instance.new("TextChatCommand")
	command.Name = "AttributeViewerCommand"
	command.PrimaryAlias = CHAT_ALIAS
	command.Triggered:Connect(function()
		gui.Enabled = not gui.Enabled
	end)
	command.Parent = TextChatService

	-- Số giây còn lại (DownedUntil, GateOpenUntil) phải tự đếm, vì Attribute không đổi
	while true do
		task.wait(REFRESH_SECONDS)
		if gui.Enabled and attributeMenu.Visible then
			for name in TIMESTAMP_ATTRIBUTES do
				updateRow(name)
			end
		end
	end
end

return AttributeViewer
