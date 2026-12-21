--!strict
-- Lobby HUD. Giao diện dựng sẵn trong StarterGui.LobbyHud (chỉnh tay trong Studio, Rojo không đụng tới);
-- script chỉ tìm object theo tên rồi đổ chữ, ẩn hiện. Đổi tên object trong LobbyHud thì sửa tên ở đây.
--   TopLeft.Status.Label   lương + đêm đã mở (attribute Money, UnlockedNight do PlayerData ghi)
--   TopLeft.Hint           chỉ dẫn người mới, chỉ hiện khi UnlockedNight = 1
--   Toast.Label            thông báo ngắn từ server (Remote LobbyNotice)
--   QuickJoin              nút góc dưới phải: mở QuickJoinMenu
--   QuickJoinMenu          bảng chọn đêm (Body.NightTabs.NightN) + số người (Body.Sizes.Size1..4, Any), nút Close.
--                          Mỗi nút số người có Label, Count (số người đang chờ, đọc attribute Members/Launching trên ô)
--   (đang đứng trên ô thì ẩn nút QuickJoin; đọc attribute PadNight do PadService ghi. Số người, đếm ngược xem trên bảng của ô)
-- Tường khoá Lobby.KhuDem.DemN.CongVao.Blocker (+ biển LockSign): trong Studio để CanCollide = true để mặc định chặn mọi người.
-- Ở máy từng người: đêm đã mở (UnlockedNight >= N và N <= MAX_OPEN_NIGHT) thì tắt va chạm, ẩn tường và biển.
-- Nhân vật do client mô phỏng nên tắt CanCollide ở máy ai thì chỉ người đó đi qua được.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local SHOW_SECONDS = 3
local QUICK_JOIN_COOLDOWN_SECONDS = 1.5
local MAX_OPEN_NIGHT = 2 -- khớp với PadService: Đêm 3 đang làm nên tường Đêm 3 luôn chặn
local LOCKED_NIGHTS = { 2, 3 } -- đêm có tường Blocker
local YELLOW = Color3.fromRGB(255, 204, 0) -- tab đêm đang chọn: nền vàng chữ đen, tab khác ngược lại
local BLACK = Color3.fromRGB(0, 0, 0)
local GREY = Color3.fromRGB(150, 150, 150)
local REFRESH_SECONDS = 0.2

local NoticeController = {}

local player = Players.LocalPlayer

local statusLabel: TextLabel = nil :: any
local hint: GuiObject = nil :: any
local toast: GuiObject = nil :: any
local toastLabel: TextLabel = nil :: any
local quickJoin: GuiButton = nil :: any
local hud: ScreenGui = nil :: any
local menu: GuiObject = nil :: any
local nightTabs: Instance = nil :: any
local sizeButtons: { [number]: GuiButton } = {} -- 1..4 theo sức chứa, 0 là FASTEST

local menuOpen = false
local selectedNight: number? = nil -- chưa chọn đêm thì các ô số người phủ đen

local showToken = 0
local lastQuickJoin = -math.huge

-- Báo rõ thiếu gì trong LobbyHud thay vì lỗi nil khó hiểu
local function need(parent: Instance, name: string): any
	local child = parent:WaitForChild(name, 10)
	assert(child, `[NoticeController] Thiếu "{name}" trong {parent:GetFullName()} (StarterGui.LobbyHud)`)
	return child
end

local function bind()
	hud = need(player:WaitForChild("PlayerGui"), "LobbyHud")
	local topLeft = need(hud, "TopLeft")
	statusLabel = need(need(topLeft, "Status"), "Label")
	hint = need(topLeft, "Hint")
	toast = need(hud, "Toast")
	toastLabel = need(toast, "Label")
	quickJoin = need(hud, "QuickJoin")
	menu = need(hud, "QuickJoinMenu")
	local body = need(menu, "Body")
	nightTabs = need(body, "NightTabs")
	local sizes = need(body, "Sizes")
	for size = 1, 4 do
		sizeButtons[size] = need(sizes, `Size{size}`)
	end
	sizeButtons[0] = need(sizes, "Any")
	menu.Visible = false
	toast.Visible = false
	hint.Visible = false
end

-- Khoá đêm --------------------------------------------------------------------------

local function refreshLockWalls(unlocked: number)
	if Config.Dev.UnlockAllNights then
		unlocked = MAX_OPEN_NIGHT -- khớp PadService: tạm mở hết cho mentor test
	end
	local lobby = workspace:FindFirstChild("Lobby")
	local area = lobby and lobby:FindFirstChild("KhuDem")
	if area == nil then
		return
	end
	for _, night in LOCKED_NIGHTS do
		local zone = area:FindFirstChild(`Dem{night}`)
		local gate = zone and zone:FindFirstChild("CongVao")
		local blocker = gate and gate:FindFirstChild("Blocker")
		if blocker and blocker:IsA("BasePart") then
			local open = night <= unlocked and night <= MAX_OPEN_NIGHT
			blocker.CanCollide = not open -- chỉ đổi ở máy này
			blocker.LocalTransparencyModifier = if open then 1 else 0
			local sign = blocker:FindFirstChild("LockSign")
			if sign and sign:IsA("SurfaceGui") then
				sign.Enabled = not open
			end
		end
	end
end

-- Lương, đêm ------------------------------------------------------------------------

local function refreshStatus()
	local money = player:GetAttribute("Money")
	local night = player:GetAttribute("UnlockedNight")
	if typeof(money) ~= "number" or typeof(night) ~= "number" then
		statusLabel.Text = "Loading..."
		hint.Visible = false
		return
	end
	statusLabel.Text = `Salary: ${money}   |   Unlocked: Night {night}`
	hint.Visible = night <= 1
	refreshLockWalls(night)
end

-- Thông báo -------------------------------------------------------------------------

local function show(text: string)
	showToken += 1
	local token = showToken
	toastLabel.Text = text
	toast.Visible = true
	task.delay(SHOW_SECONDS, function()
		if token == showToken then
			toast.Visible = false
		end
	end)
end

-- Trên ô -----------------------------------------------------------------------------

local function onPad(): boolean
	return typeof(player:GetAttribute("PadNight")) == "number"
end

-- Đang đứng trên ô thì ẩn nút (và đóng bảng chọn nếu đang mở)
local function refreshOnPad()
	if onPad() then
		quickJoin.Visible = false
		if menuOpen then
			menuOpen = false
			menu.Visible = false
		end
	else
		quickJoin.Visible = not menuOpen
	end
end

-- Bảng Quick Join -------------------------------------------------------------------

type PadInfo = { night: number, capacity: number, members: number, launching: boolean }

-- Ô lên xe đọc từ Workspace: attribute Dem, SoNguoi do map đặt; Members, Launching do PadService ghi
local function readPads(): { PadInfo }
	local list = {}
	local lobby = workspace:FindFirstChild("Lobby")
	local area = lobby and lobby:FindFirstChild("KhuDem")
	if area then
		for _, d in area:GetDescendants() do
			local night = d:GetAttribute("Dem")
			local capacity = d:GetAttribute("SoNguoi")
			if d:IsA("BasePart") and typeof(night) == "number" and typeof(capacity) == "number" then
				local members = d:GetAttribute("Members")
				table.insert(list, {
					night = night,
					capacity = capacity,
					members = if typeof(members) == "number" then members else 0,
					launching = d:GetAttribute("Launching") == true,
				})
			end
		end
	end
	return list
end

local function openNights(): { number }
	local unlocked = player:GetAttribute("UnlockedNight")
	if Config.Dev.UnlockAllNights and typeof(unlocked) == "number" then
		unlocked = MAX_OPEN_NIGHT
	end
	local list = {}
	if typeof(unlocked) == "number" then
		for night = 1, math.min(unlocked, MAX_OPEN_NIGHT) do
			table.insert(list, night)
		end
	end
	return list
end

local function setLabel(button: Instance, name: string, text: string)
	local label = button:FindFirstChild(name)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

-- Trạng thái ô số người: "idle" chưa chọn đêm (phủ đen), "open" bấm được (vàng), "full" ô đầy (vàng mờ)
local function setButtonState(button: GuiButton, state: string)
	local open = state == "open"
	button.Active = open
	button.AutoButtonColor = open
	button.BackgroundColor3 = if state == "idle" then BLACK else YELLOW
	button.BackgroundTransparency = if state == "full" then 0.55 else 0
	local textColor = if state == "idle" then GREY else BLACK
	for _, name in { "Label", "Count" } do
		local label = button:FindFirstChild(name)
		if label and label:IsA("TextLabel") then
			label.TextColor3 = textColor
		end
	end
	local border = button:FindFirstChild("InnerBorder")
	local stroke = border and border:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = if state == "idle" then GREY else BLACK
	end
end

local function refreshMenu()
	-- Tab đêm: chỉ hiện đêm đã mở, tab đang chọn vàng
	local nights = openNights()
	if selectedNight and table.find(nights, selectedNight) == nil then
		selectedNight = nil
	end
	for _, tab in nightTabs:GetChildren() do
		local n = tonumber(string.match(tab.Name, "^Night(%d+)$"))
		if n and tab:IsA("TextButton") then
			tab.Visible = table.find(nights, n) ~= nil
			local selected = n == selectedNight
			tab.BackgroundColor3 = if selected then YELLOW else BLACK
			tab.TextColor3 = if selected then BLACK else YELLOW
		end
	end

	local night = selectedNight
	local pads = if night then readPads() else {}
	-- Nút số người: số người đang chờ ở ô đông nhất cùng cỡ, của đúng đêm đang chọn
	for size = 1, 4 do
		local button = sizeButtons[size]
		if night == nil then
			button.Visible = true
			setButtonState(button, "idle")
			setLabel(button, "Count", "Pick a night")
			continue
		end
		local exists, best = false, -1
		for _, pad in pads do
			if pad.night == night and pad.capacity == size then
				exists = true
				if not pad.launching and pad.members < pad.capacity then
					best = math.max(best, pad.members)
				end
			end
		end
		button.Visible = exists
		setButtonState(button, if best >= 0 then "open" else "full")
		if best < 0 then
			setLabel(button, "Count", "Full")
		elseif size == 1 then
			setLabel(button, "Count", "Start now")
		elseif best == 0 then
			setLabel(button, "Count", "Be the first")
		else
			setLabel(button, "Count", `{best}/{size} waiting`)
		end
	end

	local any = sizeButtons[0]
	if night == nil then
		setButtonState(any, "idle")
		setLabel(any, "Count", "Pick a night")
	else
		local waitingTotal = 0
		for _, pad in pads do
			if pad.night == night and pad.capacity > 1 and not pad.launching then
				waitingTotal += pad.members
			end
		end
		setButtonState(any, "open")
		setLabel(any, "Count", if waitingTotal == 0 then "No one waiting" else `{waitingTotal} waiting`)
	end
end

local function setMenuOpen(open: boolean)
	menuOpen = open
	menu.Visible = open
	quickJoin.Visible = not open and not onPad()
	if open then
		-- Mỗi lần mở: chỉ một đêm thì chọn sẵn, nhiều đêm thì bắt chọn trước
		local nights = openNights()
		selectedNight = if #nights == 1 then nights[1] else nil
		refreshMenu()
	end
end

local function choose(size: number)
	local now = os.clock()
	if now - lastQuickJoin < QUICK_JOIN_COOLDOWN_SECONDS then
		return
	end
	local night = selectedNight
	local button = sizeButtons[size]
	if night == nil or (button and not button.Active) then
		return
	end
	lastQuickJoin = now
	Net.Fire("QuickJoin", night, size)
	setMenuOpen(false)
end

function NoticeController.Start()
	bind()

	refreshStatus()
	player:GetAttributeChangedSignal("Money"):Connect(refreshStatus)
	player:GetAttributeChangedSignal("UnlockedNight"):Connect(refreshStatus)

	Net.OnClient("LobbyNotice", function(text: any)
		if typeof(text) == "string" then
			show(text)
		end
	end)

	quickJoin.Activated:Connect(function()
		setMenuOpen(not menuOpen)
	end)
	need(menu, "Close").Activated:Connect(function()
		setMenuOpen(false)
	end)
	for size, button in sizeButtons do
		button.Activated:Connect(function()
			choose(size)
		end)
	end
	for _, tab in nightTabs:GetChildren() do
		local n = tonumber(string.match(tab.Name, "^Night(%d+)$"))
		if n and tab:IsA("GuiButton") then
			tab.Activated:Connect(function()
				selectedNight = n
				refreshMenu()
			end)
		end
	end

	-- Làm mới đều đặn: số người chờ trên bảng Quick Join đổi liên tục
	task.spawn(function()
		while true do
			refreshOnPad()
			if menuOpen then
				refreshMenu()
			end
			task.wait(REFRESH_SECONDS)
		end
	end)
end

return NoticeController