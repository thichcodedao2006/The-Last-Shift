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
--                               /sodo nga [n]        giả lập n đồng đội nằm quanh mình (0 = bỏ)
--                               /sodo dem 1|2        xem sơ đồ như đêm đó (vùng khoá) · /sodo dem  bỏ
-- Vùng khoá theo đêm (Shared/Defs/NightAreas, đọc NightState.Night): ngoài vùng mở của đêm phủ sương đen,
--   che cả toà, khu an toàn, dấu việc, Intruder ở đó. Đêm chưa khai báo vùng thì mở cả map.
-- Đồng đội nằm bò (Player.State = "Downed"): dấu chữ thập xanh có nhịp tim, vòng đếm ngược hết dần theo
--   Player.DownedUntil, tên bên dưới. Vị trí đọc Player.DownedPos do server (KnockdownService) ghi mỗi giây,
--   nên đồng đội ở xa (chưa tải về máy) vẫn hiện. Người sắp hết giờ nhất đập nhanh hơn. Không hiện chính mình.
--   Sơ đồ đang gập mà có người vừa nằm: nút M có chấm cam + vòng lan mỗi giây + viền nhấp nháy tới khi mở
--   sơ đồ, và dòng nhắc "<tên> is down · <toà> · [M] Map" (2 người: "A and B are down", 3+: "3 teammates").
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(script.Parent.HUD.Util)
local MapData = require(script.MapData)
local NightAreas = require(ReplicatedStorage.Shared.Defs.NightAreas) -- vùng vào được theo đêm
local Config = require(ReplicatedStorage.Shared.Config)
local BuildingNames = require(script.Parent.HUD.BuildingNames) -- tên toà hiển thị cho dòng nhắc đồng đội nằm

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
	-- Đồng đội nằm bò
	Downed = {
		Color = Color3.fromRGB(223, 0, 0),
		Outline = Color3.fromRGB(8, 20, 28),
		Cross = 25, -- cạnh chữ thập
		Bar = 8, -- bề dày nét chữ thập
		Ring = 20, -- bán kính vòng đếm ngược
		RingThickness = 4,
		BeatSeconds = 1.1, -- nhịp tim
		UrgentBeatSeconds = 0.6, -- người sắp hết giờ nhất (khi có từ 2 người nằm)
		BeatScale = 0.18,
		NameSize = 20,
		NameGap = 4, -- khoảng cách tên dưới vòng
		StackRange = 15, -- stud: hai người gần nhau hơn thế thì tên xếp chồng xuống
		StackGap = 18,
	},
	-- Báo trên nút M khi sơ đồ đang gập mà có đồng đội vừa nằm
	Alert = {
		Color = Color3.fromRGB(255, 170, 40),
		HintSeconds = 4,
		RingSeconds = 1, -- chấm cam: mỗi giây một vòng lan
		RingGrow = 3.2,
		HintSize = 13,
	},
	-- Sương phủ vùng khoá của đêm
	Fog = {
		-- Lớp nền xám che hẳn toà, nhãn bên dưới; trên đó 2 lớp mây xám (ảnh lặp) trôi chậm ngược chiều nhau
		Color = Color3.fromRGB(46, 52, 50), -- nền tối hơn, mây nhạt hơn: sương mỏng, đỡ loá
		Transparency = 0.1,
		Image = "rbxassetid://83167416027958", -- minimap_fog.png 512×512 (mây trắng, nền trong suốt, lặp liền mép); "" thì chỉ còn nền xám
		CloudColor = Color3.fromRGB(120, 128, 125),
		CloudTransparency = 0.62, -- cao = mây mỏng hơn
		TileSize = 520, -- cỡ một ô mây trên sơ đồ (stud); to = mây lớn, ít lộ ảnh lặp
		Drift = { Vector2.new(7, 2), Vector2.new(-4, -3) }, -- stud/giây của từng lớp mây
		RowStep = 6, -- stud: độ mịn mép đa giác theo chiều dọc (nhỏ = mịn hơn, nhiều khung hơn)
		EdgeColor = Color3.fromRGB(40, 48, 44), -- vạch mờ dọc mép vùng mở
		EdgeLine = false, -- true: vẽ vạch cứng dọc mép (cũ); false: chỉ mép mềm bên dưới
		-- Mép mềm: dải xám nhạt dần tràn vào vùng mở + các cụm mây tròn xếp dọc mép cho ranh giới lượn sóng
		Feather = 60, -- stud: bề rộng dải nhạt dần
		EdgeCloudMix = 0.3, -- dải nhạt dần pha bấy nhiêu màu mây để khớp với phần sương có mây
		PuffImage = "rbxassetid://118474924888958", -- minimap_fog_puff.png 256×256 (cụm mây trắng tròn, mép mờ); "" thì chỉ có dải nhạt dần
		PuffGap = 30, -- stud giữa hai cụm mây dọc mép
		PuffSize = Vector2.new(70, 130), -- đường kính cụm mây ngẫu nhiên trong khoảng này
		PuffJitter = 14, -- stud: lệch ngẫu nhiên vuông góc mép
		PuffTransparency = 0.55, -- cụm mây cùng màu mây (CloudColor), mờ như mây bên trong
		PuffBreath = 0.06, -- cụm mây phồng xẹp nhẹ (tỉ lệ cỡ)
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

-- Đồng đội nằm bò
type DownedInfo = { key: string, name: string, pos: Vector3, untilTime: number }
type DownedVisual = {
	root: Frame,
	beat: UIScale,
	rightGradient: UIGradient,
	leftGradient: UIGradient,
	name: TextLabel,
}
local downedVisuals: { [string]: DownedVisual } = {}
local demoDowned: { DownedInfo }? = nil
local demoNight: number? = nil -- /sodo dem: xem như đêm này
local fogNight: number? = -1 -- đêm đang vẽ sương (-1 = chưa vẽ)
-- Ảnh mây trong từng khối sương: phủ cả sơ đồ, đặt theo gốc sơ đồ nên các khối nối liền; trôi theo thời gian
local fogClouds: { { image: ImageLabel, x0: number, y0: number, drift: Vector2 } } = {}
local fogPuffs: { { image: ImageLabel, size: number, phase: number } } = {}
local buttonStroke: UIStroke
local alertBadge: Frame
local alertRing: Frame
local alertRingStroke: UIStroke
local alertHint: TextLabel
local alertOn = false
local hintUntil = 0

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
	local phone = Util.isPhone()
	local bs = if phone then Util.PhoneSideButton.Size else look.Size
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
	button.Size = UDim2.fromOffset(if phone then bs.X else bs.X + 12, bs.Y) -- thò ra ngoài mép phải để không thấy bo góc bên đó
	button.Parent = buttonAnchor
	round(button, UDim.new(0, 12))
	buttonStroke = stroke(button, Color3.new(1, 1, 1), 1)
	buttonStroke.Transparency = 0.88
	local iconPos = Vector2.new(if phone then (bs.X - look.Icon.X) / 2 else 12, (bs.Y - look.Icon.Y) / 2)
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
	key.Position = UDim2.fromOffset(42, (bs.Y - 20) / 2)
	key.Size = UDim2.fromOffset(30, 20)
	key.Font = Enum.Font.GothamBold
	key.TextSize = 11
	key.TextColor3 = look.TextColor
	key.Text = "Tab"
	key.Visible = not Util.isPhone()
	key.Parent = button
	round(key, UDim.new(0, 4))
	stroke(key, look.TextColor, 1).Transparency = 0.5

	-- Báo đồng đội nằm: chấm cam, vòng lan từ chấm, dòng nhắc bên trái nút
	local al = LOOK.Alert
	alertBadge = frame("Badge", button, Vector2.new(7, 6), Vector2.new(9, 9))
	alertBadge.BackgroundTransparency = 0
	alertBadge.BackgroundColor3 = al.Color
	alertBadge.Visible = false
	round(alertBadge, UDim.new(0.5, 0))
	alertRing, alertRingStroke = circle("BadgeRing", button, al.Color, 2)
	alertRing.Position = UDim2.fromOffset(7 + 4.5, 6 + 4.5)
	alertRing.Visible = false
	alertHint = Instance.new("TextLabel")
	alertHint.Name = "Hint"
	alertHint.AnchorPoint = Vector2.new(1, 0.5)
	alertHint.AutomaticSize = Enum.AutomaticSize.X
	alertHint.Position = UDim2.new(0, -8, 0.5, 0)
	alertHint.Size = UDim2.fromOffset(0, 26)
	alertHint.BackgroundColor3 = look.Color
	alertHint.BackgroundTransparency = 1
	alertHint.TextTransparency = 1
	alertHint.FontFace = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold)
	alertHint.TextSize = al.HintSize
	alertHint.TextColor3 = look.TextColor
	alertHint.RichText = true
	alertHint.Parent = buttonAnchor
	round(alertHint, UDim.new(0, 6))
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 9)
	pad.PaddingRight = UDim.new(0, 9)
	pad.Parent = alertHint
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
	for _, name in { "Safe", "Intruder", "Station", "Task", "Fog", "Downed", "Player" } do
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
	key.Text = if Util.isPhone() then "Close" else "[Tab]  Close"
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

-- ---------- Đồng đội nằm bò ----------

local function escapeRich(s: string): string
	return (string.gsub(string.gsub(string.gsub(s, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"))
end

-- Đồng đội đang nằm (không gồm mình), sắp hết giờ trước
local function downedList(): { DownedInfo }
	local list: { DownedInfo } = {}
	local demoList = demoDowned
	if demoList then
		-- giả lập: hết giờ thì "tự đứng dậy" như server làm với người thật
		local serverNow = workspace:GetServerTimeNow()
		for i = #demoList, 1, -1 do
			if demoList[i].untilTime <= serverNow then
				table.remove(demoList, i)
			end
		end
		if #demoList == 0 then
			demoDowned = nil
		end
		table.move(demoList, 1, #demoList, 1, list)
	end
	local source: { Player } = if demoDowned then {} else Players:GetPlayers()
	for _, p in source do
		if p ~= player and p:GetAttribute("State") == "Downed" then
			local pos = p:GetAttribute("DownedPos")
			local untilTime = p:GetAttribute("DownedUntil")
			if typeof(pos) == "Vector3" then
				table.insert(list, {
					key = tostring(p.UserId),
					name = p.DisplayName,
					pos = pos,
					untilTime = if type(untilTime) == "number" then untilTime else 0,
				})
			end
		end
	end
	table.sort(list, function(a, b)
		return a.untilTime < b.untilTime
	end)
	return list
end

-- Toà chứa điểm này (hộp nhỏ nhất), tên tiếng Anh; ngoài trời thì nil
local function buildingAt(pos: Vector3): string?
	local best: string? = nil
	local bestArea = math.huge
	for id, r in MapData.Buildings do
		if pos.X >= r.x and pos.X <= r.x + r.w and pos.Z >= r.z and pos.Z <= r.z + r.h and r.w * r.h < bestArea then
			best, bestArea = id, r.w * r.h
		end
	end
	return if best then BuildingNames.Get(best) else nil
end

-- Một nửa vòng đếm ngược: khung cắt nửa trái/phải, trong là vòng tròn có viền; UIGradient trên viền
-- (trong suốt một nửa mặt phẳng) xoay theo góc còn lại. Xoay gradient chứ không xoay vật nên khung cắt vẫn cắt đúng
local function halfRing(parent: Frame, right: boolean, d: number, radius: number, color: Color3, thickness: number): UIGradient
	local c = d / 2
	local clip = frame(if right then "Right" else "Left", parent, Vector2.new(if right then c else 0, 0), Vector2.new(c, d))
	clip.ClipsDescendants = true
	local ringFrame = frame("Ring", clip, Vector2.new(if right then -radius else c - radius, c - radius), Vector2.new(radius * 2, radius * 2))
	round(ringFrame, UDim.new(0.5, 0))
	local st = stroke(ringFrame, color, thickness)
	local g = Instance.new("UIGradient")
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(0.501, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	g.Parent = st
	return g
end

local function newDowned(info: DownedInfo): DownedVisual
	local look = LOOK.Downed
	local margin = look.RingThickness + 2
	local d = (look.Ring + margin) * 2
	local root = frame("Downed" .. info.key, layers.Downed, nil, Vector2.new(d, d))
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	local beat = Instance.new("UIScale")
	beat.Parent = root

	-- vòng nền mờ + vòng đếm ngược (2 nửa)
	local track, trackStroke = circle("Track", root, look.Color, look.RingThickness)
	track.Position = UDim2.fromOffset(d / 2, d / 2)
	track.Size = UDim2.fromOffset(look.Ring * 2, look.Ring * 2)
	trackStroke.Transparency = 0.75
	local rightGradient = halfRing(root, true, d, look.Ring, look.Color, look.RingThickness)
	local leftGradient = halfRing(root, false, d, look.Ring, look.Color, look.RingThickness)

	-- chữ thập: 2 thanh viền tối rồi 2 thanh màu đè lên (không dùng UIStroke để khỏi vạch giữa giao điểm)
	local function bar(name: string, w: number, h: number, color: Color3)
		local b = frame(name, root, nil, Vector2.new(w, h))
		b.AnchorPoint = Vector2.new(0.5, 0.5)
		b.Position = UDim2.fromOffset(d / 2, d / 2)
		b.BackgroundTransparency = 0
		b.BackgroundColor3 = color
		round(b, UDim.new(0, 2))
	end
	local o = 4
	bar("OutlineV", look.Bar + o, look.Cross + o, look.Outline)
	bar("OutlineH", look.Cross + o, look.Bar + o, look.Outline)
	bar("CrossV", look.Bar, look.Cross, look.Color)
	bar("CrossH", look.Cross, look.Bar, look.Color)

	local name = Instance.new("TextLabel")
	name.Name = "Name"
	name.BackgroundTransparency = 1
	name.AnchorPoint = Vector2.new(0.5, 0)
	name.Size = UDim2.fromOffset(200, look.NameSize + 4)
	name.Font = Enum.Font.GothamBold
	name.TextSize = look.NameSize
	name.TextColor3 = Color3.new(1, 1, 1)
	name.TextStrokeColor3 = look.Outline
	name.TextStrokeTransparency = 0.2
	name.Text = info.name
	name.Parent = layers.Downed

	return { root = root, beat = beat, rightGradient = rightGradient, leftGradient = leftGradient, name = name }
end

-- Nhịp tim kép (thình-thịch) trong một chu kỳ 0–1
local function heartbeat(phase: number): number
	local function bump(at: number): number
		local x = (phase - at) / 0.06
		return math.exp(-x * x)
	end
	return math.max(bump(0.08), bump(0.3) * 0.7)
end

local function syncDowned(now: number)
	local look = LOOK.Downed
	local list = downedList()
	local seen: { [string]: boolean } = {}
	local placed: { Vector2 } = {}
	local serverNow = workspace:GetServerTimeNow()
	local total = Config.Knockdown.DownedSeconds
	for i, info in list do
		seen[info.key] = true
		local v = downedVisuals[info.key]
		if v == nil then
			v = newDowned(info)
			downedVisuals[info.key] = v
		end
		local m = toMap(info.pos.X, info.pos.Z)
		local e = LOOK.EdgeMargin
		m = Vector2.new(math.clamp(m.X, e, F.width - e), math.clamp(m.Y, e, F.height - e))
		v.root.Position = UDim2.fromOffset(m.X, m.Y)
		-- vòng đếm ngược: phần còn lại p chạy theo chiều kim đồng hồ từ đỉnh
		local p = math.clamp((info.untilTime - serverNow) / total, 0, 1)
		local angle = p * 360
		v.rightGradient.Rotation = math.min(angle, 180)
		v.leftGradient.Rotation = 180 + math.max(0, angle - 180)
		-- nhịp tim; người sắp hết giờ nhất (đầu danh sách) đập nhanh hơn khi có từ 2 người
		local period = if i == 1 and #list > 1 then look.UrgentBeatSeconds else look.BeatSeconds
		v.beat.Scale = 1 + look.BeatScale * heartbeat((now % period) / period)
		-- tên dưới vòng; gần người đã vẽ thì xếp chồng xuống
		local stack = 0
		for _, other in placed do
			if (other - m).Magnitude < look.StackRange then
				stack += 1
			end
		end
		table.insert(placed, m)
		v.name.Text = info.name
		v.name.Position = UDim2.fromOffset(m.X, m.Y + look.Ring + look.RingThickness + look.NameGap + stack * look.StackGap)
	end
	for key, v in downedVisuals do
		if not seen[key] then
			v.root:Destroy()
			v.name:Destroy()
			downedVisuals[key] = nil
		end
	end
end

-- ---------- báo trên nút M ----------

local function hintText(list: { DownedInfo }): string
	local key = if Util.isPhone() then "Map" else `<font color="#{LOOK.Alert.Color:ToHex()}">[Tab]</font> Map`
	if #list == 1 then
		local where = buildingAt(list[1].pos)
		return `<b>{escapeRich(list[1].name)}</b> is down{if where then " · " .. escapeRich(where) else ""}  ·  {key}`
	elseif #list == 2 then
		return `<b>{escapeRich(list[1].name)}</b> and <b>{escapeRich(list[2].name)}</b> are down  ·  {key}`
	end
	return `<b>{#list} teammates</b> are down  ·  {key}`
end

-- Có đồng đội vừa nằm: sơ đồ đang gập thì bật chấm cam + dòng nhắc
local function raiseAlert()
	if isOpen then
		return
	end
	task.defer(function()
		local list = downedList()
		if #list == 0 then
			return
		end
		alertOn = true
		alertHint.Text = hintText(list)
		hintUntil = os.clock() + LOOK.Alert.HintSeconds
		-- nút nảy ra một nhịp
		button.Position = UDim2.fromOffset(-10, 0)
		TweenService:Create(button, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(0, 0),
		}):Play()
	end)
end

local function updateAlert(dt: number)
	local al = LOOK.Alert
	if alertOn and #downedList() == 0 then
		alertOn = false -- mọi người đã đứng dậy / chết
		hintUntil = 0
	end
	local show = alertOn and button.Visible
	alertBadge.Visible = show
	alertRing.Visible = show
	if show then
		local phase = (os.clock() % al.RingSeconds) / al.RingSeconds
		local dd = 9 * (1 + (al.RingGrow - 1) * phase)
		alertRing.Size = UDim2.fromOffset(dd, dd)
		alertRingStroke.Transparency = phase
		local wave = 0.5 + 0.5 * math.sin(os.clock() * 4.5)
		buttonStroke.Color = al.Color
		buttonStroke.Thickness = 2
		buttonStroke.Transparency = 0.1 + 0.6 * wave
	elseif buttonStroke.Thickness ~= 1 then
		buttonStroke.Color = Color3.new(1, 1, 1)
		buttonStroke.Thickness = 1
		buttonStroke.Transparency = 0.88
	end
	local showHint = os.clock() < hintUntil and button.Visible
	alertHint.TextTransparency = Util.approach(alertHint.TextTransparency, if showHint then 0 else 1, 10, dt)
	alertHint.BackgroundTransparency = 0.2 + 0.8 * alertHint.TextTransparency
end

local function powerOut(): boolean
	if demo.power ~= nil then
		return demo.power
	end
	return nightState ~= nil and nightState:GetAttribute("PowerOut") == true
end

-- ---------- vùng khoá theo đêm ----------

type FogBlock = { x0: number, x1: number, y0: number, y1: number }

local function currentNight(): number
	if demoNight then
		return demoNight
	end
	local value = nightState and nightState:GetAttribute("Night")
	return if type(value) == "number" then value else 1
end

-- Đa giác vùng mở của đêm, đổi sang toạ độ sơ đồ; nil nếu đêm đó mở cả map
local function openPolygons(night: number): { { Vector2 } }?
	local area = NightAreas[night]
	if area == nil then
		return nil
	end
	local polys: { { Vector2 } } = {}
	for _, r in area.Rects or {} do
		local a = toMap(r.x, r.z)
		local b = toMap(r.x + r.w, r.z + r.h)
		table.insert(polys, { a, Vector2.new(b.X, a.Y), b, Vector2.new(a.X, b.Y) })
	end
	for _, poly in area.Polygons or {} do
		local points: { Vector2 } = {}
		for _, pt in poly do
			table.insert(points, toMap(pt[1], pt[2]))
		end
		if #points >= 3 then
			table.insert(polys, points)
		end
	end
	return if #polys > 0 then polys else nil
end

-- Các đoạn mở [x0, x1] trên một hàng ngang y (hợp của mọi đa giác, luật chẵn lẻ từng đa giác)
local function openSpans(polys: { { Vector2 } }, y: number): { { number } }
	local spans: { { number } } = {}
	for _, points in polys do
		local xs: { number } = {}
		local n = #points
		for i = 1, n do
			local a, b = points[i], points[i % n + 1]
			if (a.Y <= y and b.Y > y) or (b.Y <= y and a.Y > y) then
				table.insert(xs, a.X + (y - a.Y) / (b.Y - a.Y) * (b.X - a.X))
			end
		end
		table.sort(xs)
		for i = 1, #xs - 1, 2 do
			table.insert(spans, { xs[i], xs[i + 1] })
		end
	end
	-- gộp các đoạn chồng nhau
	table.sort(spans, function(a, b)
		return a[1] < b[1]
	end)
	local merged: { { number } } = {}
	for _, sp in spans do
		local last = merged[#merged]
		if last and sp[1] <= last[2] then
			last[2] = math.max(last[2], sp[2])
		else
			table.insert(merged, { sp[1], sp[2] })
		end
	end
	return merged
end

-- Vẽ lại sương cho đêm hiện tại: quét từng hàng RowStep stud, phần ngoài đoạn mở là khung đen;
-- hàng liền nhau có cùng phần khoá thì gộp thành một khung cao hơn cho ít khung
local function syncFog()
	local night = currentNight()
	if night == fogNight then
		return
	end
	fogNight = night
	local layer = layers.Fog
	layer:ClearAllChildren()
	table.clear(fogClouds)
	table.clear(fogPuffs)
	local polys = openPolygons(night)
	if polys == nil then
		return
	end
	local look = LOOK.Fog
	local step = look.RowStep
	local open: { [string]: FogBlock } = {} -- khoá của hàng trước, theo "x0:x1"
	local function flush(b: FogBlock)
		local f = frame("Fog", layer, Vector2.new(b.x0, b.y0), Vector2.new(b.x1 - b.x0, b.y1 - b.y0))
		f.BackgroundTransparency = look.Transparency
		f.BackgroundColor3 = look.Color
		if look.Image ~= "" then
			f.ClipsDescendants = true
			local tile = look.TileSize
			for _, drift in look.Drift do
				local cloud = image("Cloud", f, look.Image, Vector2.new(F.width + tile * 2, F.height + tile * 2))
				cloud.ScaleType = Enum.ScaleType.Tile
				cloud.TileSize = UDim2.fromOffset(tile, tile)
				cloud.ImageColor3 = look.CloudColor
				cloud.ImageTransparency = look.CloudTransparency
				table.insert(fogClouds, { image = cloud, x0 = b.x0, y0 = b.y0, drift = drift })
			end
		end
	end
	local y = 0
	while y < F.height do
		local mid = y + step / 2
		local locked: { { number } } = {}
		local xPos = 0
		for _, sp in openSpans(polys, mid) do
			local a, b = math.clamp(sp[1], 0, F.width), math.clamp(sp[2], 0, F.width)
			if a > xPos then
				table.insert(locked, { xPos, a })
			end
			xPos = math.max(xPos, b)
		end
		if xPos < F.width then
			table.insert(locked, { xPos, F.width })
		end
		local nextOpen: { [string]: FogBlock } = {}
		for _, sp in locked do
			local key = string.format("%.1f:%.1f", sp[1], sp[2])
			local b = open[key]
			if b then
				b.y1 = y + step
				open[key] = nil
			else
				b = { x0 = sp[1], x1 = sp[2], y0 = y, y1 = y + step }
			end
			nextOpen[key] = b
		end
		for _, b in open do
			flush(b) -- hàng này không còn khối đó: vẽ ra
		end
		open = nextOpen
		y += step
	end
	for _, b in open do
		flush(b)
	end
	-- Mép mềm: với mỗi cạnh nằm trong sơ đồ, một dải xám nhạt dần về phía vùng mở và một hàng cụm mây
	local function insideOpen(pt: Vector2): boolean
		for _, points in polys do
			local inside = false
			local n = #points
			for i = 1, n do
				local a, b = points[i], points[i % n + 1]
				if (a.Y > pt.Y) ~= (b.Y > pt.Y) and pt.X < a.X + (pt.Y - a.Y) / (b.Y - a.Y) * (b.X - a.X) then
					inside = not inside
				end
			end
			if inside then
				return true
			end
		end
		return false
	end
	local rng = Random.new(night * 7919)
	for _, points in polys do
		local n = #points
		for i = 1, n do
			local a, b = points[i], points[i % n + 1]
			local len = (b - a).Magnitude
			local mid = (a + b) / 2
			local onMap = mid.X > 1 and mid.X < F.width - 1 and mid.Y > 1 and mid.Y < F.height - 1
			if len > 0 and onMap then
				local dir = (b - a) / len
				local normal = Vector2.new(-dir.Y, dir.X) -- trục Y cục bộ của khung xoay theo cạnh
				local openSide = if insideOpen(mid + normal * 2) then normal else -normal
				local angle = math.deg(math.atan2(dir.Y, dir.X))
				-- dải nhạt dần: đậm ở mép, trong suốt hẳn sau Feather stud phía vùng mở
				local strip = frame("Feather", layer, nil, Vector2.new(len + look.Feather, look.Feather))
				strip.AnchorPoint = Vector2.new(0.5, 0.5)
				local c = mid + openSide * (look.Feather / 2)
				strip.Position = UDim2.fromOffset(c.X, c.Y)
				strip.Rotation = angle
				strip.BackgroundTransparency = 0
				strip.BackgroundColor3 = look.Color:Lerp(look.CloudColor, look.EdgeCloudMix)
				local g = Instance.new("UIGradient")
				g.Rotation = if openSide == normal then 90 else -90
				g.Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, look.Transparency),
					NumberSequenceKeypoint.new(0.45, 0.6),
					NumberSequenceKeypoint.new(1, 1),
				})
				g.Parent = strip
				-- cụm mây dọc mép
				if look.PuffImage ~= "" then
					local count = math.max(1, math.floor(len / look.PuffGap))
					for k = 0, count do
						local size = look.PuffSize.X + rng:NextNumber() * (look.PuffSize.Y - look.PuffSize.X)
						local along = a + dir * (len * k / count)
						local p = along + openSide * ((rng:NextNumber() * 2 - 1) * look.PuffJitter)
						local puff = image("Puff", layer, look.PuffImage, Vector2.new(size, size))
						puff.AnchorPoint = Vector2.new(0.5, 0.5)
						puff.Position = UDim2.fromOffset(p.X, p.Y)
						puff.ScaleType = Enum.ScaleType.Stretch
						puff.ImageColor3 = look.CloudColor
						puff.ImageTransparency = look.PuffTransparency
						table.insert(fogPuffs, { image = puff, size = size, phase = rng:NextNumber() * math.pi * 2 })
					end
				end
			end
			if look.EdgeLine and len > 0 then
				local edge = frame("Edge", layer, nil, Vector2.new(len, 2))
				edge.AnchorPoint = Vector2.new(0.5, 0.5)
				edge.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
				edge.Rotation = math.deg(math.atan2(b.Y - a.Y, b.X - a.X))
				edge.BackgroundTransparency = 0.3
				edge.BackgroundColor3 = look.EdgeColor
			end
		end
	end
end

local function render(now: number)
	syncFog() -- phủ sương vùng khoá của đêm hiện tại (Defs/NightAreas)
	-- mây trôi: lệch theo thời gian, quay vòng trong một ô để ảnh lặp không lộ mép
	local tile = LOOK.Fog.TileSize
	for _, c in fogClouds do
		local ox = (now * c.drift.X) % tile
		local oy = (now * c.drift.Y) % tile
		c.image.Position = UDim2.fromOffset(-c.x0 - tile + ox, -c.y0 - tile + oy)
	end
	local breath = LOOK.Fog.PuffBreath
	for _, puff in fogPuffs do
		local d = puff.size * (1 + breath * math.sin(now * 0.8 + puff.phase))
		puff.image.Size = UDim2.fromOffset(d, d)
	end
	syncIntruders()
	syncTask()
	syncDowned(now)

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
	if open then
		alertOn = false -- đã mở sơ đồ: thôi báo
		hintUntil = 0
	end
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
	local right = if Util.isPhone() then Util.PhoneSideButton.Right * k else 0
	buttonAnchor.Position = UDim2.new(1, -right, 0.5, (look.Size.Y / 2 + look.Below - (look.Size.Y + look.Below) / 2) * k)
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
		elseif action == "nga" then
			-- giả lập n đồng đội nằm quanh mình (cách 40 stud, giờ chạy thật); 0 = bỏ
			local n = tonumber(value) or 1
			if n <= 0 then
				demoDowned = nil
			else
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				local base = if root and root:IsA("BasePart") then root.Position else Vector3.zero
				local list: { DownedInfo } = {}
				for i = 1, n do
					local a = i / n * math.pi * 2
					table.insert(list, {
						key = "demo" .. i,
						name = "Teammate" .. i,
						pos = base + Vector3.new(math.cos(a) * 40, 0, math.sin(a) * 40),
						untilTime = workspace:GetServerTimeNow() + Config.Knockdown.DownedSeconds * (1 - (i - 1) * 0.25),
					})
				end
				demoDowned = list
				raiseAlert()
			end
		elseif action == "dem" then
			demoNight = tonumber(value)
		elseif action == "that" then
			demoNight = nil
			demo = {}
			demoDowned = nil
		else
			print("[Minimap] /sodo mo · /sodo do 12,16 · /sodo dien · /sodo viec 27 · /sodo nga [n] · /sodo dem 1|2 · /sodo that")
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

	-- Đồng đội vừa nằm bò: báo trên nút M (sơ đồ đang gập)
	local function watchPlayer(p: Player)
		if p == player then
			return
		end
		p:GetAttributeChangedSignal("State"):Connect(function()
			if p:GetAttribute("State") == "Downed" then
				raiseAlert()
			end
		end)
	end
	for _, p in Players:GetPlayers() do
		watchPlayer(p)
	end
	Players.PlayerAdded:Connect(watchPlayer)

	RunService.RenderStepped:Connect(function(dt: number)
		if isOpen then
			render(os.clock())
		end
		updateAlert(dt)
	end)

	if LOOK.Demo then
		demoCommand()
	end
end

return Minimap
