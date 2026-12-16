--!strict
-- Controllers/Presentation/Minimap (cụm K7 Trình bày, phía client)
-- Sơ đồ doanh trại: bấm M (hoặc nút sơ đồ dưới nút J ở mép phải) để mở, bấm M lần nữa để gập. Không giới hạn
-- (góp ý 11/12 #9, #35) Mở thì thả chuột (Cursor.Set "Map"); gập bằng M, Q, nút [M] Close góc trên phải,
-- hoặc bấm chuột ra ngoài sơ đồ.
-- thời gian mở; đang xem thì đi chậm
-- (client báo Remote MapOpen, server MovementService nhân tốc độ Config.Minimap.SpeedMult).
-- Không chữ, không chú giải: mỗi loại khu tự nói bằng màu và nhịp chuyển động.
--   Nguy hiểm · toà có Intruder (NightState.IntruderBuildings = "07,12"): đỏ đậm, sọc chéo, viền dày đập mỗi giây,
--     quầng đỏ, sóng đỏ lan ra, biển cảnh báo tam giác vàng. Không bao giờ chấm vị trí quái.
--   An toàn · 41 / 33 / 42 (MapData.SafeZones): quầng xanh "thở" chậm, viền xanh.
--   Việc đang cầm (Player.ActiveTask → NightState.Tasks/<mã>): toà của bước hiện tại (S<Step>Building, không có
--     thì Building), viền cam có vệt sáng chạy quanh + ghim cam nhấp nhô. Việc xong thì thôi đánh dấu.
--   Trạm điện 06 / 24 (MapData.PowerStations): chỉ hiện khi NightState.PowerOut, vòng vàng lan; nền tối đi.
--   Mình: mũi tên trắng theo hướng camera, vòng sáng lan. Không hiện đồng đội.
-- Ảnh nền: sơ đồ 1590×1030 (1 px = 1 stud) cắt 4 mảnh 795×515 vì Roblox giới hạn ảnh 1024 px (LOOK.Tiles).
--   Chưa có ID thì vẽ tạm khối các toà kèm số. Biểu tượng (mũi tên, biển cảnh báo, ghim, tia sét) chưa có ID thì
--   vẽ tạm bằng khung.
-- Lệnh thử (Studio, LOOK.Demo): /sodo mo             mở / gập sơ đồ (như bấm M)
--                               /sodo do 12,16       giả lập Intruder ở toà 12 và 16 · /sodo do  bỏ
--                               /sodo dien           bật / tắt giả lập mất điện
--                               /sodo viec 27        giả lập việc đang cầm ở toà 27 · /sodo viec  bỏ
--                               /sodo that           bỏ hết giả lập, đọc dữ liệu thật
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(script.Parent.HUD.Util)
local MapData = require(script.MapData)

local Minimap = {}

-- Thông số hình ảnh (px trên sơ đồ 1590×1030 = stud), không phải số cân bằng game
local LOOK = {
	DisplayWidth = 1500, -- sơ đồ rộng bấy nhiêu px trên màn 1920×1080, dù vùng world (MapData.Frame) rộng bao nhiêu stud
	MinScale = 0.3,
	MapImage = "rbxassetid://89229609166895",
	ArrowImage = "rbxassetid://112104872325119", -- minimap_icon_arrow (64×64)
	WarnImage = "rbxassetid://110033503242724", -- minimap_icon_warn (64×64)
	PinImage = "rbxassetid://125776332894954", -- minimap_icon_pin (64×80)
	BoltImage = "rbxassetid://139454435697661", -- minimap_icon_bolt (64×64)
	ButtonIcon = "rbxassetid://75285796412901", -- minimap_icon_button (64×64, trắng): biểu tượng sơ đồ gấp trên nút M
	Button = {
		Size = Vector2.new(78, 52),
		Icon = Vector2.new(28, 28),
		Below = 10, -- khoảng cách dưới nút J
		Scale = 1.5, -- phóng cả nút M, bằng nút J (Notebook LOOK.Button.Scale)
		Color = Color3.fromRGB(18, 16, 14),
		TextColor = Color3.fromRGB(241, 241, 238),
		MinScale = 0.5,
	},
	BaseColor = Color3.fromRGB(20, 28, 23),
	Border = Color3.fromRGB(57, 68, 60),
	Backdrop = 0.45, -- độ trong suốt lớp đen phủ màn hình lúc mở (thấp = tối hơn)
	Close = { W = 210, H = 58, Margin = 18, TextSize = 30 }, -- nút [M] Close góc trên phải sơ đồ (px sơ đồ)
	OpenSeconds = 0.22,
	OpenFrom = 0.94, -- mở ra từ cỡ này lên 1
	BlackoutDim = 0.6, -- độ trong suốt lớp đen phủ nền khi mất điện (1 = không tối)
	EdgeMargin = 12, -- ra ngoài khung thì mũi tên nằm cách mép bấy nhiêu
	Player = { Size = 44, Ring = 13, RingGrow = 22, RingSeconds = 0.9, Color = Color3.fromRGB(80, 200, 255) },
	Task = {
		Color = Color3.fromRGB(255, 178, 56),
		Pad = 5,
		Fill = 0.78,
		Stroke = 3.5,
		RunSeconds = 1.6, -- vệt sáng chạy hết một vòng viền
		Pin = Vector2.new(30, 38),
		BobPx = 2,
		BobSpeed = 4,
	},
	Intruder = {
		Dark = Color3.fromRGB(122, 13, 6),
		DarkTransparency = 0.25,
		Stripe = Color3.fromRGB(255, 42, 26),
		StripeWidth = 5,
		StripeGap = 10,
		Edge = Color3.fromRGB(255, 59, 42),
		EdgeMin = 3,
		EdgeMax = 5,
		Glow = 8,
		Wave = 60, -- sóng lan thêm bấy nhiêu px mỗi nhịp
		Warn = 40,
		WarnPulse = 0.12,
		BeatSeconds = 1,
	},
	Safe = {
		Color = Color3.fromRGB(76, 195, 138),
		Edge = Color3.fromRGB(111, 224, 165),
		Pad = 4,
		BreathSeconds = 5.6,
	},
	Station = {
		Color = Color3.fromRGB(255, 211, 107),
		Icon = 30,
		Wave = 22,
		WaveSeconds = 1.2,
	},
	Demo = true,
}

local player = Players.LocalPlayer
local F = MapData.Frame

local input: any = nil
local gui: ScreenGui
local backdrop: Frame
local closeButton: TextButton
local cursor: any = nil
local holder: Frame -- cỡ sơ đồ, co giãn theo màn hình
local sheet: Frame -- khung sơ đồ, phóng nhẹ lúc mở
local fitScale: UIScale
local popScale: UIScale
local buttonAnchor: Frame
local buttonScale: UIScale
local button: TextButton
local dim: Frame
local layers: { [string]: Frame } = {}

local isOpen = false
local nightState: Instance? = nil

-- Giả lập (lệnh /sodo); nil là đọc dữ liệu thật
local demo: { intruder: { string }?, power: boolean?, task: string? } = {}

type SafeVisual = { glow: Frame }
type IntruderVisual = {
	root: Frame,
	glow: Frame,
	stripes: CanvasGroup,
	edge: UIStroke,
	wave: Frame,
	waveStroke: UIStroke,
	warn: Frame,
	warnScale: UIScale,
	center: Vector2,
	radius: number,
}
type TaskVisual = { root: Frame, gradient: UIGradient, pin: GuiObject, top: Vector2, id: string }
type StationVisual = { wave: Frame, stroke: UIStroke, icon: GuiObject, id: string }

local safeVisuals: { SafeVisual } = {}
local intruders: { [string]: IntruderVisual } = {}
local taskVisual: TaskVisual? = nil
local stations: { StationVisual } = {}
local arrow: GuiObject
local ring: Frame
local ringStroke: UIStroke

-- ---------- tiện ích ----------

local function toMap(x: number, z: number): Vector2
	return Vector2.new(x - F.minX, z - F.minZ)
end

local function frame(name: string, parent: Instance, pos: Vector2?, size: Vector2?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	local p = pos or Vector2.zero
	local s = size or Vector2.zero
	f.Position = UDim2.fromOffset(p.X, p.Y)
	f.Size = UDim2.fromOffset(s.X, s.Y)
	f.Parent = parent
	return f
end

local function round(parent: GuiObject, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

local function stroke(parent: GuiObject, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
	return s
end

local function image(name: string, parent: Instance, id: string, size: Vector2): ImageLabel
	local img = Instance.new("ImageLabel")
	img.Name = name
	img.BackgroundTransparency = 1
	img.Image = id
	img.ScaleType = Enum.ScaleType.Fit
	img.Size = UDim2.fromOffset(size.X, size.Y)
	img.Interactable = false
	img.Parent = parent
	return img
end

-- Vòng tròn rỗng (sóng lan): Frame bo tròn hẳn, chỉ có viền
local function circle(name: string, parent: Instance, color: Color3, thickness: number): (Frame, UIStroke)
	local f = frame(name, parent)
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	round(f, UDim.new(0.5, 0))
	return f, stroke(f, color, thickness)
end

local function wave01(now: number, seconds: number): number
	return (now % seconds) / seconds
end

-- ---------- dựng khung ----------


local function buildBase()
	local base = frame(
		"Base",
		sheet,
		Vector2.zero,
		Vector2.new(F.width, F.height)
	)

	base.BackgroundTransparency = 0
	base.BackgroundColor3 = LOOK.BaseColor

	if LOOK.MapImage ~= "" then
		local img = image(
			"MapImage",
			base,
			LOOK.MapImage,
			Vector2.new(F.width, F.height)
		)

		img.Position = UDim2.fromOffset(0, 0)
		img.ScaleType = Enum.ScaleType.Stretch

		return
	end

	-- Fallback nếu chưa có ảnh nền
	for id, r in MapData.Buildings do
		local p = toMap(r.x, r.z)

		local b = frame(
			"B" .. id,
			base,
			p,
			Vector2.new(r.w, r.h)
		)

		b.BackgroundTransparency = 0.82
		b.BackgroundColor3 = Color3.fromRGB(201, 209, 200)

		stroke(
			b,
			Color3.fromRGB(201, 209, 200),
			1.5
		).Transparency = 0.45

		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Font = Enum.Font.GothamBold
		label.TextSize = 15
		label.TextColor3 = Color3.fromRGB(230, 236, 230)
		label.Text = id
		label.Parent = b
	end
end


local function buildSafe()
	local look = LOOK.Safe
	for i, r in MapData.SafeZones do
		local p = toMap(r.x, r.z)
		local glow = frame("SafeGlow" .. i, layers.Safe, p - Vector2.new(look.Pad, look.Pad), Vector2.new(r.w + look.Pad * 2, r.h + look.Pad * 2))
		glow.BackgroundTransparency = 0.8
		glow.BackgroundColor3 = look.Color
		round(glow, UDim.new(0, 6))
		local edge = frame("SafeEdge" .. i, layers.Safe, p, Vector2.new(r.w, r.h))
		round(edge, UDim.new(0, 4))
		stroke(edge, look.Edge, 2.5)
		table.insert(safeVisuals, { glow = glow })
	end
end

local function buildStations()
	local look = LOOK.Station
	for i, s in MapData.PowerStations do
		local p = toMap(s.x, s.z)
		local w, st = circle("StationWave" .. i, layers.Station, look.Color, 2)
		w.Position = UDim2.fromOffset(p.X, p.Y)
		local icon: GuiObject
		if LOOK.BoltImage ~= "" then
			icon = image("Station" .. i, layers.Station, LOOK.BoltImage, Vector2.new(look.Icon, look.Icon))
		else
			local f = frame("Station" .. i, layers.Station, nil, Vector2.new(look.Icon, look.Icon))
			f.BackgroundTransparency = 0
			f.BackgroundColor3 = Color3.fromRGB(58, 42, 6)
			round(f, UDim.new(0.5, 0))
			stroke(f, look.Color, 2)
			local t = Instance.new("TextLabel")
			t.BackgroundTransparency = 1
			t.Size = UDim2.fromScale(1, 1)
			t.Font = Enum.Font.GothamBlack
			t.TextSize = 18
			t.TextColor3 = look.Color
			t.Text = "⚡"
			t.Parent = f
			icon = f
		end
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromOffset(p.X, p.Y)
		table.insert(stations, { wave = w, stroke = st, icon = icon, id = s.id })
	end
end

local function buildPlayer()
	local look = LOOK.Player
	ring, ringStroke = circle("PlayerRing", layers.Player, look.Color, 2)
	if LOOK.ArrowImage ~= "" then
		local img = image("Arrow", layers.Player, LOOK.ArrowImage, Vector2.new(look.Size, look.Size))
		img.ImageColor3 = look.Color
		arrow = img
	else
		local t = Instance.new("TextLabel")
		t.Name = "Arrow"
		t.BackgroundTransparency = 1
		t.Size = UDim2.fromOffset(look.Size, look.Size)
		t.FontFace = Font.new("rbxasset://fonts/families/Arimo.json", Enum.FontWeight.Bold)
		t.TextSize = look.Size
		t.TextColor3 = Color3.new(1, 1, 1)
		t.TextStrokeColor3 = Color3.fromRGB(11, 18, 14)
		t.TextStrokeTransparency = 0
		t.Text = "▲"
		t.Parent = layers.Player
		arrow = t
	end
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
end

-- Nút M ở mép phải, dưới nút J (chép kiểu nút J trong Notebook)
local function buildButton(parent: ScreenGui)
	local look = LOOK.Button
	local bs = look.Size
	buttonAnchor = frame("MButton", parent, nil, bs)
	buttonAnchor.AnchorPoint = Vector2.new(1, 0)
	buttonScale = Instance.new("UIScale")
	buttonScale.Parent = buttonAnchor
	button = Instance.new("TextButton")
	button.Name = "Button"
	button.Text = ""
	button.AutoButtonColor = false
	button.BackgroundColor3 = look.Color
	button.BackgroundTransparency = 0.28
	button.Size = UDim2.fromOffset(bs.X + 12, bs.Y) -- thò ra ngoài mép phải để không thấy bo góc bên đó
	button.Parent = buttonAnchor
	round(button, UDim.new(0, 12))
	stroke(button, Color3.new(1, 1, 1), 1).Transparency = 0.88
	local iconPos = Vector2.new(12, (bs.Y - look.Icon.Y) / 2)
	if LOOK.ButtonIcon ~= "" then
		local icon = image("Icon", button, LOOK.ButtonIcon, look.Icon)
		icon.Position = UDim2.fromOffset(iconPos.X, iconPos.Y)
		icon.ImageColor3 = look.TextColor
	else
		-- Tạm: tờ sơ đồ gấp ba bằng ba khung
		local w = look.Icon.X / 3
		for i = 0, 2 do
			local panel = frame("Fold" .. i, button, iconPos + Vector2.new(i * w, if i == 1 then 0 else 3), Vector2.new(w - 2, look.Icon.Y - 3))
			stroke(panel, look.TextColor, 2)
		end
	end
	local key = Instance.new("TextLabel")
	key.BackgroundColor3 = Color3.new(0, 0, 0)
	key.BackgroundTransparency = 0.4
	key.Position = UDim2.fromOffset(46, (bs.Y - 20) / 2)
	key.Size = UDim2.fromOffset(20, 20)
	key.Font = Enum.Font.GothamBold
	key.TextSize = 11
	key.TextColor3 = look.TextColor
	key.Text = "M"
	key.Parent = button
	round(key, UDim.new(0, 4))
	stroke(key, look.TextColor, 1).Transparency = 0.5
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "Minimap"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 3 -- trên HUD, dưới sổ giao ca
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	backdrop = frame("Backdrop", gui, nil, nil)
	backdrop.Visible = false
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.new(0, 0, 0)

	local size = Vector2.new(F.width, F.height)
	holder = frame("Holder", gui, nil, size)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.Visible = false
	fitScale = Instance.new("UIScale")
	fitScale.Parent = holder

	sheet = frame("Sheet", holder, nil, size)
	sheet.AnchorPoint = Vector2.new(0.5, 0.5)
	sheet.Position = UDim2.fromScale(0.5, 0.5)
	sheet.ClipsDescendants = true
	round(sheet, UDim.new(0, 6))
	stroke(sheet, LOOK.Border, 2)
	popScale = Instance.new("UIScale")
	popScale.Parent = sheet

	buildBase()
	dim = frame("Blackout", sheet, Vector2.zero, size)
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	for _, name in { "Safe", "Intruder", "Station", "Task", "Player" } do
		layers[name] = frame(name, sheet, Vector2.zero, size)
	end
	buildSafe()
	buildStations()
	buildPlayer()
	buildButton(gui)

	-- Nút [M] Close góc trên phải, nằm trên sơ đồ (ngoài vùng cắt của sheet)
	local c = LOOK.Close
	closeButton = Instance.new("TextButton")
	closeButton.Name = "CloseButton"
	closeButton.Text = ""
	closeButton.AutoButtonColor = false
	closeButton.BackgroundColor3 = Color3.new(0, 0, 0)
	closeButton.BackgroundTransparency = 0.35
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.fromOffset(size.X - c.Margin, c.Margin)
	closeButton.Size = UDim2.fromOffset(c.W, c.H)
	closeButton.ZIndex = 20
	closeButton.Parent = holder
	round(closeButton, UDim.new(0, 8))
	local closeStroke = stroke(closeButton, LOOK.Button.TextColor, 2)
	closeStroke.Transparency = 0.3
	local font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold)
	local key = Instance.new("TextLabel")
	key.Name = "Key"
	key.BackgroundTransparency = 1
	key.FontFace = font
	key.TextSize = c.TextSize
	key.TextColor3 = LOOK.Button.TextColor
	key.Text = "[M]  Close"
	key.Size = UDim2.fromScale(1, 1)
	key.ZIndex = 21
	key.Parent = closeButton
	closeButton.MouseEnter:Connect(function()
		closeButton.BackgroundTransparency = 0.1
	end)
	closeButton.MouseLeave:Connect(function()
		closeButton.BackgroundTransparency = 0.35
	end)
end

-- ---------- Intruder ----------

local function newIntruder(id: string, r: MapData.Rect): IntruderVisual
	local look = LOOK.Intruder
	local p = toMap(r.x, r.z)
	local size = Vector2.new(r.w, r.h)
	local root = frame("Intruder" .. id, layers.Intruder, Vector2.zero, Vector2.new(F.width, F.height))

	local glow = frame("Glow", root, p - Vector2.new(look.Glow, look.Glow), size + Vector2.new(look.Glow * 2, look.Glow * 2))
	glow.BackgroundColor3 = look.Stripe
	round(glow, UDim.new(0, 8))

	local center = p + size / 2
	local radius = math.max(r.w, r.h) / 2
	local wave, waveStroke = circle("Wave", root, look.Edge, 3)
	wave.Position = UDim2.fromOffset(center.X, center.Y)

	local fill = frame("Fill", root, p, size)
	fill.BackgroundTransparency = look.DarkTransparency
	fill.BackgroundColor3 = look.Dark

	-- Sọc chéo 45°: CanvasGroup để cắt gọn phần sọc thò ra ngoài toà
	local stripes = Instance.new("CanvasGroup")
	stripes.Name = "Stripes"
	stripes.BackgroundTransparency = 1
	stripes.Position = UDim2.fromOffset(p.X, p.Y)
	stripes.Size = UDim2.fromOffset(r.w, r.h)
	stripes.Parent = root
	local step = look.StripeGap * math.sqrt(2)
	local length = (r.w + r.h) * 1.5
	local x = -r.h / 2
	while x <= r.w + r.h / 2 do
		local s = frame("S", stripes, nil, Vector2.new(look.StripeWidth, length))
		s.AnchorPoint = Vector2.new(0.5, 0.5)
		s.Position = UDim2.fromOffset(x, r.h / 2)
		s.Rotation = 45
		s.BackgroundTransparency = 0
		s.BackgroundColor3 = look.Stripe
		x += step
	end

	local edgeFrame = frame("Edge", root, p, size)
	local edge = stroke(edgeFrame, look.Edge, look.EdgeMin)

	local warn = frame("Warn", root, nil, Vector2.new(look.Warn, look.Warn))
	warn.AnchorPoint = Vector2.new(0.5, 0.5)
	warn.Position = UDim2.fromOffset(center.X, center.Y)
	local warnScale = Instance.new("UIScale")
	warnScale.Parent = warn
	if LOOK.WarnImage ~= "" then
		image("Icon", warn, LOOK.WarnImage, Vector2.new(look.Warn, look.Warn))
	else
		-- Tạm: biển hình thoi vàng có dấu chấm than
		local d = frame("Diamond", warn, nil, Vector2.new(look.Warn * 0.66, look.Warn * 0.66))
		d.AnchorPoint = Vector2.new(0.5, 0.5)
		d.Position = UDim2.fromScale(0.5, 0.5)
		d.Rotation = 45
		d.BackgroundTransparency = 0
		d.BackgroundColor3 = Color3.fromRGB(255, 210, 31)
		round(d, UDim.new(0, 3))
		stroke(d, Color3.fromRGB(26, 4, 2), 2.5)
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.Size = UDim2.fromScale(1, 1)
		t.Font = Enum.Font.GothamBlack
		t.TextSize = look.Warn * 0.55
		t.TextColor3 = Color3.fromRGB(26, 4, 2)
		t.Text = "!"
		t.ZIndex = 2
		t.Parent = warn
	end

	return {
		root = root,
		glow = glow,
		stripes = stripes,
		edge = edge,
		wave = wave,
		waveStroke = waveStroke,
		warn = warn,
		warnScale = warnScale,
		center = center,
		radius = radius,
	}
end

local function intruderIds(): { string }
	if demo.intruder then
		return demo.intruder
	end
	local ids = {}
	local value = nightState and nightState:GetAttribute("IntruderBuildings")
	if typeof(value) == "string" then
		for id in string.gmatch(value, "[^,%s]+") do
			table.insert(ids, id)
		end
	end
	return ids
end

local function syncIntruders()
	local want: { [string]: boolean } = {}
	for _, id in intruderIds() do
		local r = MapData.Buildings[id]
		if r then
			want[id] = true
			if intruders[id] == nil then
				intruders[id] = newIntruder(id, r)
			end
		end
	end
	for id, v in intruders do
		if not want[id] then
			v.root:Destroy()
			intruders[id] = nil
		end
	end
end

-- ---------- Việc đang cầm ----------

local function taskBuilding(): string?
	if demo.task ~= nil then
		return if demo.task ~= "" then demo.task else nil
	end
	local id = player:GetAttribute("ActiveTask")
	if typeof(id) ~= "string" or id == "" then
		return nil
	end
	local folder = nightState and nightState:FindFirstChild("Tasks")
	local row = folder and folder:FindFirstChild(id)
	if row == nil or row:GetAttribute("Done") == true then
		return nil
	end
	local step = row:GetAttribute("Step")
	local building = if type(step) == "number" then row:GetAttribute(`S{step}Building`) else nil
	if typeof(building) ~= "string" or building == "" then
		building = row:GetAttribute("Building")
	end
	return if typeof(building) == "string" and building ~= "" then building else nil
end

local function newTask(id: string, r: MapData.Rect): TaskVisual
	local look = LOOK.Task
	local p = toMap(r.x, r.z) - Vector2.new(look.Pad, look.Pad)
	local size = Vector2.new(r.w + look.Pad * 2, r.h + look.Pad * 2)
	local root = frame("Task", layers.Task, Vector2.zero, Vector2.new(F.width, F.height))
	local box = frame("Box", root, p, size)
	box.BackgroundTransparency = look.Fill
	box.BackgroundColor3 = look.Color
	round(box, UDim.new(0, 4))
	local s = stroke(box, look.Color, look.Stroke)
	-- Vệt sáng chạy quanh viền: gradient trong suốt xoay vòng trên UIStroke
	local gradient = Instance.new("UIGradient")
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(0.42, 0.55),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(0.58, 0.55),
		NumberSequenceKeypoint.new(1, 0.55),
	})
	gradient.Parent = s

	local pin: GuiObject
	if LOOK.PinImage ~= "" then
		pin = image("Pin", root, LOOK.PinImage, look.Pin)
	else
		-- Tạm: chấm cam tròn có tâm tối
		local f = frame("Pin", root, nil, Vector2.new(look.Pin.X, look.Pin.X))
		f.BackgroundTransparency = 0
		f.BackgroundColor3 = look.Color
		round(f, UDim.new(0.5, 0))
		stroke(f, Color3.fromRGB(11, 18, 14), 2)
		local dot = frame("Dot", f, nil, Vector2.new(look.Pin.X * 0.36, look.Pin.X * 0.36))
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.BackgroundTransparency = 0
		dot.BackgroundColor3 = Color3.fromRGB(11, 18, 14)
		round(dot, UDim.new(0.5, 0))
		pin = f
	end
	pin.AnchorPoint = Vector2.new(0.5, 1)
	return { root = root, gradient = gradient, pin = pin, top = Vector2.new(p.X + size.X / 2, p.Y), id = id }
end

local function syncTask()
	local id = taskBuilding()
	local current = taskVisual
	if current and current.id ~= id then
		current.root:Destroy()
		taskVisual = nil
	end
	if id and taskVisual == nil then
		local r = MapData.Buildings[id]
		if r then
			taskVisual = newTask(id, r)
		end
	end
end

-- ---------- vẽ mỗi khung hình ----------

local function powerOut(): boolean
	if demo.power ~= nil then
		return demo.power
	end
	return nightState ~= nil and nightState:GetAttribute("PowerOut") == true
end

local function render(now: number)
	syncIntruders()
	syncTask()

	-- Mất điện: nền tối đi, trạm điện hiện ra
	local blackout = powerOut()
	dim.BackgroundTransparency = if blackout then LOOK.BlackoutDim else 1
	layers.Station.Visible = blackout
	if blackout then
		local look = LOOK.Station
		local k = wave01(now, look.WaveSeconds)
		local d = (look.Icon / 2 + k * look.Wave) * 2
		-- Chỉ hiện trạm phải sửa trong đêm này (NightState.PowerStation); chưa có thì hiện hết
		local current = nightState and nightState:GetAttribute("PowerStation")
		for _, s in stations do
			local shown = current == nil or s.id == current
			s.wave.Visible = shown
			s.icon.Visible = shown
			s.wave.Size = UDim2.fromOffset(d, d)
			s.stroke.Transparency = k
		end
	end

	-- An toàn: thở chậm
	local calm = 0.5 + 0.5 * math.sin(now * 2 * math.pi / LOOK.Safe.BreathSeconds)
	for _, v in safeVisuals do
		v.glow.BackgroundTransparency = 1 - (0.18 + 0.17 * calm)
	end

	-- Nguy hiểm: đập mỗi giây
	local il = LOOK.Intruder
	local beat = wave01(now, il.BeatSeconds)
	local pulse = 0.5 + 0.5 * math.cos(beat * 2 * math.pi)
	for _, v in intruders do
		v.glow.BackgroundTransparency = 1 - (0.25 + 0.35 * pulse)
		v.stripes.GroupTransparency = 1 - (0.35 + 0.3 * pulse)
		v.edge.Thickness = il.EdgeMin + (il.EdgeMax - il.EdgeMin) * pulse
		local d = (v.radius + beat * il.Wave) * 2
		v.wave.Size = UDim2.fromOffset(d, d)
		v.waveStroke.Transparency = 1 - (1 - beat) * 0.8
		v.warnScale.Scale = 1 + il.WarnPulse * pulse
	end

	-- Việc đang cầm: vệt sáng chạy, ghim nhấp nhô
	local t = taskVisual
	if t then
		local look = LOOK.Task
		t.gradient.Rotation = (now / look.RunSeconds % 1) * 360
		local bob = math.sin(now * look.BobSpeed) * look.BobPx
		t.pin.Position = UDim2.fromOffset(t.top.X, t.top.Y - 2 + bob)
	end

	-- Mình
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local camera = workspace.CurrentCamera
	if root and root:IsA("BasePart") then
		local m = toMap(root.Position.X, root.Position.Z)
		local e = LOOK.EdgeMargin
		m = Vector2.new(math.clamp(m.X, e, F.width - e), math.clamp(m.Y, e, F.height - e))
		arrow.Visible = true
		ring.Visible = true
		arrow.Position = UDim2.fromOffset(m.X, m.Y)
		local look = if camera then camera.CFrame.LookVector else root.CFrame.LookVector
		arrow.Rotation = math.deg(math.atan2(look.X, -look.Z))
		local pl = LOOK.Player
		local k = wave01(now, pl.RingSeconds)
		local d = (pl.Ring + k * pl.RingGrow) * 2
		ring.Position = arrow.Position
		ring.Size = UDim2.fromOffset(d, d)
		ringStroke.Transparency = 1 - (1 - k) * 0.7
	else
		arrow.Visible = false
		ring.Visible = false
	end
end

-- ---------- mở / gập ----------

local function setOpen(open: boolean)
	if isOpen == open then
		return
	end
	isOpen = open
	Net.Fire("MapOpen", open) -- server cho đi chậm khi đang xem
	if cursor then
		cursor.Set("Map", open) -- thả chuột để bấm nút Close / bấm ra ngoài
	end
	button.Visible = not open
	holder.Visible = open
	backdrop.Visible = open
	if open then
		render(os.clock())
		backdrop.BackgroundTransparency = 1
		popScale.Scale = LOOK.OpenFrom
		local info = TweenInfo.new(LOOK.OpenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(backdrop, info, { BackgroundTransparency = LOOK.Backdrop }):Play()
		TweenService:Create(popScale, info, { Scale = 1 }):Play()
	end
end

local function updateScale()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local view = camera.ViewportSize
	local fit = math.min(view.X / Util.DesignSize.X, view.Y / Util.DesignSize.Y)
	fitScale.Scale = math.clamp(fit, LOOK.MinScale, Util.MaxScale) * LOOK.DisplayWidth / F.width
	-- Nút M: cùng cách co giãn với nút J (Notebook), đặt ngay dưới nút J
	local look = LOOK.Button
	local k = math.clamp(fit, look.MinScale, Util.MaxScale) * look.Scale
	buttonScale.Scale = k
	-- Cụm J + M nằm giữa mép phải: nút J đã nhích lên (Size.Y + Below) / 2 (Notebook ButtonGroupShift)
	buttonAnchor.Position = UDim2.new(1, 0, 0.5, (look.Size.Y / 2 + look.Below - (look.Size.Y + look.Below) / 2) * k)
end

local function demoCommand()
	local command = Instance.new("TextChatCommand")
	command.Name = "MinimapDemoCommand"
	command.PrimaryAlias = "/sodo"
	command.Triggered:Connect(function(_source: TextSource, message: string)
		local action, value = string.match(message, "^%S+%s*(%S*)%s*(%S*)")
		action = string.lower(action or "")
		value = value or ""
		if action == "mo" then
			setOpen(not isOpen)
		elseif action == "do" then
			local ids = {}
			for id in string.gmatch(value, "[^,]+") do
				table.insert(ids, id)
			end
			demo.intruder = ids
		elseif action == "dien" then
			demo.power = not powerOut()
		elseif action == "viec" then
			demo.task = value
		elseif action == "that" then
			demo = {}
		else
			print("[Minimap] /sodo mo · /sodo do 12,16 · /sodo dien · /sodo viec 27 · /sodo that")
		end
	end)
	command.Parent = TextChatService
end

function Minimap.Init(controllers: { [string]: any })
	input = controllers.Input
	cursor = controllers.Cursor
	build()
end

function Minimap.Start()
	gui.Parent = player:WaitForChild("PlayerGui")
	updateScale()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end

	if input then
		input.Pressed:Connect(function(action: string)
			if action == "Map" then
				setOpen(not isOpen)
			elseif action == "MinigameExit" and isOpen then
				setOpen(false) -- Q cũng gập sơ đồ, giống bảng giao task
			end
		end)
	end
	button.Activated:Connect(function()
		setOpen(true)
	end)
	closeButton.Activated:Connect(function()
		setOpen(false)
	end)
	-- Bấm chuột ra ngoài sơ đồ thì gập
	backdrop.Active = true
	backdrop.InputBegan:Connect(function(inputObject: InputObject)
		local t = inputObject.UserInputType
		if not isOpen or (t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch) then
			return
		end
		local p = Vector2.new(inputObject.Position.X, inputObject.Position.Y)
		local a, s = sheet.AbsolutePosition, sheet.AbsoluteSize
		if p.X < a.X or p.Y < a.Y or p.X > a.X + s.X or p.Y > a.Y + s.Y then
			setOpen(false)
		end
	end)
	-- Chết / hồi sinh giữa lúc xem: gập lại để server thôi đi chậm
	player.CharacterAdded:Connect(function()
		setOpen(false)
	end)

	task.spawn(function()
		nightState = ReplicatedStorage:WaitForChild("NightState")
	end)

	RunService.RenderStepped:Connect(function()
		if isOpen then
			render(os.clock())
		end
	end)

	if LOOK.Demo then
		demoCommand()
	end
end

return Minimap
