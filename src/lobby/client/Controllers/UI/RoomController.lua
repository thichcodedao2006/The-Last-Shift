--!strict
-- Bảng chọn nhân vật ở lobby. Hiện khi người chơi có attribute PadRoom (PadService mở phòng sau khi đủ người và đếm xong).
-- Màn hình tối đen dần rồi bảng mới hiện. Bấm START (PadDeparting) thì bảng mất, giữ màn đen; TeleportScreen vẽ loading.
-- Mỗi nhân vật trong RoleDefs một panel; người khác đã chọn thì panel mờ. Chọn rồi nút READY mới sáng.
-- Chủ phòng (PadHost) có nút START thay cho READY, sáng khi mình đã chọn và mọi người khác đã sẵn sàng.
-- Hình trên panel là model thật mặc đủ đồ, đặt trong ReplicatedStorage.RoleModels của place Lobby (tên model = mã role);
-- đổi đồ trong MacDongPhuc / CauHinhDongPhuc thì phải dựng lại model. Thiếu model thì hiện ảnh RoleDefs.Portrait.
-- Client chỉ gửi PickRole / RoomAction; server kiểm lại hết. Người cùng phòng là người có cùng PadRoom.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local RoleDefs = require(ReplicatedStorage.Shared.Defs.RoleDefs)

local YELLOW = Color3.fromRGB(255, 204, 0)
local BLACK = Color3.fromRGB(0, 0, 0)
local DARK = Color3.fromRGB(20, 20, 20)
local GREY = Color3.fromRGB(150, 150, 150)
local DISABLED = Color3.fromRGB(45, 45, 45)
local WHITE = Color3.fromRGB(235, 235, 235)
local GREEN = Color3.fromRGB(90, 200, 110)
local FONT = Enum.Font.GothamBold
local PANEL_SIZE = Vector2.new(940, 560)
local REFRESH_SECONDS = 0.1
local FADE_SECONDS = 0.6

type Card = { button: TextButton, stroke: UIStroke, portrait: ViewportFrame | ImageLabel, owner: TextLabel }

local RoomController = {}

local player = Players.LocalPlayer

local gui: ScreenGui = nil :: any
local backdrop: TextButton = nil :: any
local panel: Frame = nil :: any
local wasOpen = false
local fadeEndsAt = 0
local title: TextLabel = nil :: any
local roster: TextLabel = nil :: any
local status: TextLabel = nil :: any
local mainButton: TextButton = nil :: any
local cards: { [string]: Card } = {}
local mainAction: string? = nil -- nút chính đang gửi gì; nil là nút tối, bấm không làm gì

local function corner(parent: Instance)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 8)
	c.Parent = parent
end

local function label(parent: Instance, size: UDim2, pos: UDim2, textSize: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = FONT
	l.TextSize = textSize
	l.TextColor3 = color
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Size = size
	l.Position = pos
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, size: UDim2, pos: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.BackgroundColor3 = YELLOW
	b.TextColor3 = BLACK
	b.Font = FONT
	b.TextSize = 22
	b.Text = text
	b.Size = size
	b.Position = pos
	b.Parent = parent
	corner(b)
	return b
end

local function portraitOf(role: string): ViewportFrame | ImageLabel
	local folder = ReplicatedStorage:FindFirstChild("RoleModels")
	local source = folder and folder:FindFirstChild(role)
	if source == nil or not source:IsA("Model") then
		local image = Instance.new("ImageLabel")
		image.Image = RoleDefs[role].Portrait
		image.ScaleType = Enum.ScaleType.Fit
		return image
	end
	local view = Instance.new("ViewportFrame")
	view.Ambient = Color3.fromRGB(170, 170, 170)
	view.LightColor = Color3.fromRGB(255, 255, 255)
	view.LightDirection = Vector3.new(-1, -1, 1)
	local world = Instance.new("WorldModel") -- áo quần chỉ hiện trên Humanoid nằm trong WorldModel
	world.Parent = view
	local model = source:Clone()
	model:PivotTo(CFrame.Angles(0, math.rad(-20), 0))
	model.Parent = world
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 0.4, -13), Vector3.new(0, -0.1, 0))
	camera.Parent = view
	view.CurrentCamera = camera
	return view
end

-- Người cùng phòng, chủ phòng đứng đầu
local function roommates(): { Player }
	local room = player:GetAttribute("PadRoom")
	local list = {}
	for _, p in Players:GetPlayers() do
		-- Nhóm trước đang chờ teleport vẫn giữ PadRoom của ô này: không tính
		if p:GetAttribute("PadRoom") == room and not p:GetAttribute("PadDeparting") then
			table.insert(list, p)
		end
	end
	table.sort(list, function(a, b)
		local hostA, hostB = a:GetAttribute("PadHost") == true, b:GetAttribute("PadHost") == true
		if hostA ~= hostB then
			return hostA
		end
		return a.UserId < b.UserId
	end)
	return list
end

local function refresh()
	local open = player:GetAttribute("PadRoom") ~= nil
	local departing = player:GetAttribute("PadDeparting") == true
	if open ~= wasOpen then
		wasOpen = open
		fadeEndsAt = os.clock() + FADE_SECONDS
		gui.Enabled = true
		TweenService:Create(backdrop, TweenInfo.new(FADE_SECONDS), { BackgroundTransparency = if open then 0 else 1 }):Play()
	end
	local faded = os.clock() >= fadeEndsAt
	panel.Visible = open and faded and not departing
	if not open and faded then
		gui.Enabled = false
	end
	if not open or departing then
		return
	end

	local isHost = player:GetAttribute("PadHost") == true
	local isReady = player:GetAttribute("PadReady") == true
	local myRole = player:GetAttribute("Role")
	local ownerOf: { [string]: Player } = {}
	local lines = {}
	local waiting = 0
	for _, p in roommates() do
		local role = p:GetAttribute("Role")
		if typeof(role) == "string" then
			ownerOf[role] = p
		end
		local state = "CHOOSING"
		if p:GetAttribute("PadHost") == true then
			state = "HOST"
		elseif p:GetAttribute("PadReady") == true then
			state = "READY"
		else
			waiting += 1
		end
		table.insert(lines, `{p.DisplayName} [{state}]`)
	end

	title.Text = `NIGHT {player:GetAttribute("PadNight") or "?"} - CHOOSE YOUR CHARACTER`
	roster.Text = table.concat(lines, "     ")

	for role, card in cards do
		local owner = ownerOf[role]
		local mine = owner == player
		local taken = owner ~= nil and not mine
		card.owner.Text = if mine then "YOU" elseif owner then owner.DisplayName else ""
		card.owner.TextColor3 = if mine then YELLOW else GREY
		card.stroke.Color = if mine then YELLOW else GREY
		card.stroke.Thickness = if mine then 4 else 1
		card.portrait.ImageTransparency = if taken then 0.7 else 0
		card.button.AutoButtonColor = not taken and (isHost or not isReady)
	end

	if isHost then
		mainAction = if myRole ~= nil and waiting == 0 then "Start" else nil
		mainButton.Text = "START"
		status.Text = if myRole == nil
			then "Pick a character"
			elseif waiting > 0 then `Waiting for {waiting} player{if waiting == 1 then "" else "s"}`
			else "Everyone is ready"
	else
		mainAction = if isReady then "Unready" elseif myRole ~= nil then "Ready" else nil
		mainButton.Text = if isReady then "CANCEL READY" else "READY"
		status.Text = if isReady
			then "Waiting for the host to start"
			elseif myRole == nil then "Pick a character"
			else "Press READY when you are set"
	end
	mainButton.Active = mainAction ~= nil
	mainButton.AutoButtonColor = mainAction ~= nil
	mainButton.BackgroundColor3 = if mainAction == nil then DISABLED elseif isReady and not isHost then GREEN else YELLOW
	mainButton.TextColor3 = if mainAction == nil then GREY else BLACK
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "RoomUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 20
	gui.Enabled = false

	backdrop = Instance.new("TextButton") -- nút: nuốt mọi cú bấm; Modal thả chuột kể cả khi đang góc nhìn thứ nhất
	backdrop.Name = "Backdrop"
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.Modal = true
	backdrop.Selectable = false
	backdrop.BackgroundColor3 = BLACK
	backdrop.BackgroundTransparency = 1
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.Parent = gui

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromOffset(PANEL_SIZE.X, PANEL_SIZE.Y)
	panel.BackgroundColor3 = DARK
	panel.Visible = false
	panel.Parent = gui
	corner(panel)
	local border = Instance.new("UIStroke")
	border.Color = YELLOW
	border.Thickness = 2
	border.Parent = panel

	-- Màn hình nhỏ (điện thoại) thì thu cả bảng cho vừa
	local scale = Instance.new("UIScale")
	scale.Parent = panel
	local function fit()
		local screen = gui.AbsoluteSize
		scale.Scale = math.clamp(math.min(screen.X / PANEL_SIZE.X, screen.Y / PANEL_SIZE.Y) * 0.94, 0.2, 1)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)

	title = label(panel, UDim2.new(1, -40, 0, 36), UDim2.fromOffset(20, 16), 26, YELLOW)
	roster = label(panel, UDim2.new(1, -40, 0, 26), UDim2.fromOffset(20, 56), 16, WHITE)

	for role, def in RoleDefs do
		local card = button(panel, "", UDim2.fromOffset(210, 340), UDim2.fromOffset(20 + (def.Order - 1) * 230, 98))
		card.Name = role
		card.BackgroundColor3 = BLACK
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = card
		local portrait = portraitOf(role)
		portrait.BackgroundTransparency = 1
		portrait.Size = UDim2.fromOffset(190, 230)
		portrait.Position = UDim2.fromOffset(10, 12)
		portrait.Parent = card
		label(card, UDim2.new(1, -12, 0, 26), UDim2.fromOffset(6, 246), 20, WHITE).Text = def.Name
		local perk = label(card, UDim2.new(1, -20, 0, 36), UDim2.fromOffset(10, 274), 14, YELLOW)
		perk.TextWrapped = true
		perk.Text = def.Perk
		local owner = label(card, UDim2.new(1, -12, 0, 22), UDim2.fromOffset(6, 314), 16, GREY)
		cards[role] = { button = card, stroke = stroke, portrait = portrait, owner = owner }
		card.Activated:Connect(function()
			Net.Fire("PickRole", role)
		end)
	end

	local leave = button(panel, "LEAVE", UDim2.fromOffset(160, 56), UDim2.fromOffset(20, 480))
	leave.Name = "Leave"
	leave.BackgroundColor3 = BLACK
	leave.TextColor3 = WHITE
	leave.Activated:Connect(function()
		Net.Fire("RoomAction", "Leave")
	end)
	status = label(panel, UDim2.fromOffset(460, 56), UDim2.fromOffset(200, 480), 18, WHITE)
	mainButton = button(panel, "READY", UDim2.fromOffset(240, 56), UDim2.fromOffset(680, 480))
	mainButton.Name = "Main"
	mainButton.Activated:Connect(function()
		if mainAction then
			Net.Fire("RoomAction", mainAction)
		end
	end)

	gui.Parent = player:WaitForChild("PlayerGui")
	fit()
end

function RoomController.Start()
	build()
	-- Trạng thái nằm rải trên attribute của mọi người trong phòng: làm mới đều đặn như bảng Quick Join
	while true do
		refresh()
		task.wait(REFRESH_SECONDS)
	end
end

return RoomController
