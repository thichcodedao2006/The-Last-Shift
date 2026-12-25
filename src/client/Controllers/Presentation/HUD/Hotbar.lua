--!strict
-- Controllers/Presentation/HUD/Hotbar (cụm K7 Trình bày, phía client)
-- Phần 6 · Ô đèn pin + 2 ô vật phẩm (giữa mép dưới, ngay trên thanh stamina)
--   [F đèn pin]   [1 đồ] [2 đồ]   [G] bỏ   (ô phím F/1/2 nằm ở góc trên trái mỗi ô)
--   Ô đèn pin: icon màu có hai ảnh, flash_on (kính vàng sáng) khi đèn sáng và flash_off khi tắt; đèn đang chập (bị dí)
--   hoặc chớp vì pin yếu thì chuyển sang flash_off và giật nhẹ theo đúng nhịp đèn thật
--   (đọc Hotspot.Enabled của đèn server trên đầu nhân vật, giống Controllers/Player/Flashlight).
--   Icon đèn nằm giữa ô. Pin là 5 vạch LED nằm ngay dưới ô đèn, dài bằng ô, trên một dải nền tối: xanh lá khi đầy, chuyển dần sang cam rồi đỏ; dưới Config.Flashlight.LowThreshold thì nhấp nháy.
--   Vạch cuối mờ dần theo phần pin còn lại trong vạch đó, để thấy pin đang tụt (mỗi vạch = 1/5 pin, khoảng 48 giây).
--   Ô vật phẩm: trống thì nền nhạt; nhặt đồ thì ô nảy một nhịp và hiện tên đồ phía trên vài giây; dùng/bỏ đồ thì icon thu nhỏ biến mất.
--   1, 2 chọn ô (Controllers/Player/Items): ô đang chọn có viền sáng và nhô lên. Ô đang chọn có đồ thì bên phải
--   khay hiện gợi ý "[Chuột trái] dùng" và "[G] bỏ".
--   Màn cảm ứng: chạm ô đèn = F, chạm ô đồ = 1 / 2, hai nút USE / DROP thay cho gợi ý phím; không có bàn phím thì ẩn ô phím.
--   Đọc Attribute của người chơi: Battery, FlashlightOn, Item1, Item2 (docs/contracts.md).
--   Nền ô (slot_bg), icon đèn pin và icon 9 món đồ (LOOK.ItemIcons) là ảnh đã tải lên; mã đồ chưa có ảnh thì hiện chữ tắt.
--   2 ô đồ đọc Item1/Item2 do ItemService ghi (LOOK.DemoItems = true để chạy dữ liệu giả xem icon); đèn pin luôn đọc dữ liệu thật.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(script.Parent.Util)
local Input = require(script.Parent.Parent.Parent.Player.Input)
local Items = require(script.Parent.Parent.Parent.Player.Items)

local corner = Util.corner
local plainFrame = Util.plainFrame
local tween = Util.tween
local approach = Util.approach

local player = Players.LocalPlayer

local Hotbar = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080 trong Figma), không phải số cân bằng game
local LOOK = {
	-- Ghim giữa mép dưới của hàng ô vào giữa mép dưới màn hình, nhấc lên khỏi thanh stamina
	AnchorPoint = Vector2.new(0.5, 1),
	ScreenPoint = Vector2.new(0.5, 1),
	Offset = Vector2.new(0, -40),
	MinScale = 0.5,
	Scale = 1.5, -- phóng cả hàng ô đèn pin + vật phẩm (ô khoảng 84 px ở 1080p)
	SizeCommand = false, -- true: bật lệnh chat /hotbar <hệ số> để thử cỡ trong lúc chơi
	SlotSize = 56,
	SlotGap = 10, -- giữa 2 ô đồ
	FlashlightGap = 22, -- ô đèn pin đứng tách ra bên trái
	-- Ảnh từ Figma (trắng, nền trong suốt); để "" thì vẽ tạm bằng code
	SlotImage = "rbxassetid://96269395117245", -- slot_bg 112×112; để "" thì vẽ tạm bằng code
	FlashlightOffImage = "rbxassetid://93241786042300", -- flash_off 96×96: kính tối
	FlashlightOnImage = "rbxassetid://129290642373507", -- flash_on 96×96: kính vàng sáng, chồng khít flash_off
	BeamImage = "", -- flashlight_beam 96×96 (tuỳ chọn), chỉ hiện khi đèn sáng
	-- Icon đồ 256×256 (thư mục HUD_256). Khoá là mã đồ, phải trùng giá trị ItemService ghi vào Item1/Item2.
	-- Mã chưa có ảnh thì hiện 3 chữ cái đầu
	ItemIcons = {
		PhaoChuot = "rbxassetid://122438250995450",
		ChiaVanNang = "rbxassetid://139054918331234",
		PhaoSang = "rbxassetid://79720866372842", -- tạm dùng icon đèn bão tới khi có icon pháo sáng
		PinDuPhong = "rbxassetid://95848104463443",
		BangCoChan = "rbxassetid://135856893504346",
		NuocTangLuc = "rbxassetid://82158777986861",
		ChaiThuyTinh = "rbxassetid://74520741703544",
		-- BangGac chưa có icon: hiện chữ tắt
	} :: { [string]: string },
	-- Tên hiện phía trên ô lúc vừa nhặt; mã chưa có tên thì hiện chính mã
	ItemNames = {
		PhaoChuot = "Firecracker",
		ChiaVanNang = "Master key",
		PhaoSang = "Flare",
		PinDuPhong = "Spare battery",
		BangCoChan = "Ankle wrap",
		NuocTangLuc = "Energy drink",
		ChaiThuyTinh = "Glass bottle",
		BangGac = "Bandage",
	} :: { [string]: string },
	-- Nền ô vẽ tạm
	SlotColor = Color3.fromRGB(0, 0, 0),
	SlotTransparency = 0.45,
	EmptyTransparency = 0.7, -- ô đồ trống nhạt hơn (nền vẽ tạm)
	EmptyImageTransparency = 0.45, -- ô đồ trống nhạt hơn (nền ảnh slot_bg)
	SlotCorner = 10,
	SlotStrokeTransparency = 0.8,
	IconSize = 36,
	IconOffTransparency = 0.55, -- icon tạm (emoji) khi đèn tắt hoặc đang chập
	OnStrokeColor = Color3.fromRGB(255, 220, 140), -- viền ô đèn pin ấm lên khi đèn sáng
	-- Vạch pin
	Battery = {
		Segments = 5,
		H = 6, -- độ dày vạch; độ rộng tự chia sao cho cả dải dài bằng ô
		Gap = 2,
		BelowGap = 6, -- khoảng cách từ mép dưới ô đèn tới dải vạch
		BackPad = 2, -- dải nền tối sau vạch, rộng thêm mỗi bên
		BackTransparency = 0.25,
		OffTransparency = 0.8, -- vạch đã hết pin vẫn thấy mờ
		-- Màu theo lượng pin; ở giữa hai mốc thì pha dần
		Colors = {
			{ at = 1.0, color = Color3.fromRGB(63, 207, 90) }, -- xanh lá (cùng màu sanity cao)
			{ at = 0.6, color = Color3.fromRGB(150, 220, 70) },
			{ at = 0.4, color = Color3.fromRGB(255, 150, 40) }, -- cam
			{ at = 0.15, color = Color3.fromRGB(255, 60, 45) }, -- đỏ
		},
		LowBlinkPerSecond = 3,
	},
	-- Ô phím nhỏ ở góc trên trái mỗi ô (tâm ô phím đặt tại điểm Offset tính từ góc ô)
	Key = { W = 22, H = 18, TextSize = 13, Corner = 4, Transparency = 0.25, Offset = Vector2.new(4, 4) },
	Font = Enum.Font.GothamBold,
	NameFont = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	TextColor = Color3.fromRGB(255, 255, 255),
	TextStrokeTransparency = 0.3,
	PlaceholderTextSize = 16, -- chữ tắt thay icon đồ
	PickupBump = 1.15,
	PickupNameSeconds = 2.5,
	PickupNameSize = 22, -- tên đồ lúc nhặt và dòng báo dùng không được (14 → 22, Nam 09/12)
	UseSeconds = 0.25, -- icon thu nhỏ khi dùng/bỏ đồ
	DropHint = "drop", -- "[G] bỏ"
	UseKey = "LMB", -- "[Chuột trái] dùng"
	UseHint = "use",
	HintRowGap = 6, -- giữa hai dòng gợi ý
	SelectColor = Color3.fromRGB(255, 220, 140), -- viền ô đang chọn (cùng màu viền đèn sáng)
	SelectThickness = 2.5,
	SelectScale = 1.08, -- ô đang chọn to hơn một chút
	SelectLift = 4, -- và nhô lên bấy nhiêu px
	DropHintSize = 18, -- chữ thường "bỏ" cỡ này thì cao ngang chữ G trong ô phím (Key.TextSize 13, chữ hoa)
	DropHintScale = 1.25, -- phóng cả cụm "[G] bỏ" (ô phím G và chữ), canh giữa theo chiều cao ô
	DropKey = "G",
	-- Màn cảm ứng: MinScale nhỏ hơn PC cho đỡ che màn hình (ô khoảng 35 px trên điện thoại), vùng chạm rộng hơn ô
	Touch = {
		MinScale = 0.42,
		TapPad = Vector2.new(5, 10), -- vùng chạm nới thêm mỗi phía (ngang: nửa khe giữa 2 ô)
		ButtonW = 68,
		ButtonGap = 6,
		TextSize = 17,
		UseColor = Color3.fromRGB(47, 107, 52),
		DropColor = Color3.fromRGB(40, 40, 40),
		Transparency = 0.2,
	},
	DemoItems = false, -- true: 2 ô đồ chạy dữ liệu giả để xem icon; false: đọc Item1/Item2 thật (ItemService)
}

type ItemSlot = {
	key: string, -- Attribute đọc: Item1 / Item2
	frame: Frame,
	bg: GuiObject,
	stroke: UIStroke?,
	icon: ImageLabel,
	label: TextLabel, -- chữ tắt khi chưa có ảnh
	iconScale: UIScale,
	bump: UIScale,
	nameTag: TextLabel,
	ring: Frame, -- viền ô đang chọn
	selectScale: UIScale,
	baseY: number,
	current: string,
	nameUntil: number,
}

local root: Frame
local lightBg: GuiObject
local lightStroke: UIStroke?
local lightIcon: GuiObject -- flash_off (ImageLabel) khi có ảnh, emoji (TextLabel) khi vẽ tạm
local lightOnIcon: ImageLabel? = nil -- flash_on, chồng khít lên flash_off
local lightBeam: ImageLabel?
local segments: { Frame } = {}
local itemSlots: { ItemSlot } = {}
local dropHint: Frame
local touchUse: TextButton? = nil -- nút USE trên màn cảm ứng (đổi chữ khi đang ôm bóng rổ)
local demoItems: { [string]: string } = { Item1 = "", Item2 = "" }
local jitter = Random.new()

-- Nền ô: ảnh nếu có, không thì khung bo góc tối có viền mảnh
local function slotBackground(parent: Frame): (GuiObject, UIStroke?)
	local look = LOOK
	if look.SlotImage ~= "" then
		local img = Instance.new("ImageLabel")
		img.Name = "Bg"
		img.Image = look.SlotImage
		img.BackgroundTransparency = 1
		img.Size = UDim2.fromScale(1, 1)
		img.Parent = parent
		return img, nil
	end
	local f = plainFrame("Bg", Vector2.new(look.SlotSize, look.SlotSize), Vector2.zero, parent)
	f.BackgroundColor3 = look.SlotColor
	f.BackgroundTransparency = look.SlotTransparency
	corner(f, look.SlotCorner)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = look.TextColor
	stroke.Transparency = look.SlotStrokeTransparency
	stroke.Thickness = 1
	stroke.Parent = f
	return f, stroke
end

-- Ô phím nhỏ (F / 1 / 2 / G) kiểu ô phím J của bảng task
local function keyChip(text: string, parent: Instance, position: UDim2, anchor: Vector2, width: number?): Frame
	local k = LOOK.Key
	local chip = Instance.new("Frame")
	chip.Name = "Key"
	chip.AnchorPoint = anchor
	chip.Position = position
	chip.Size = UDim2.fromOffset(width or k.W, k.H)
	chip.BackgroundColor3 = Color3.new(0, 0, 0)
	chip.BackgroundTransparency = k.Transparency
	chip.ZIndex = 4
	chip.Parent = parent
	corner(chip, k.Corner)
	local border = Instance.new("UIStroke")
	border.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	border.Color = LOOK.TextColor
	border.Transparency = 0.5
	border.Parent = chip
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = LOOK.Font
	label.TextSize = k.TextSize
	label.TextColor3 = LOOK.TextColor
	label.Text = text
	label.ZIndex = 5
	label.Parent = chip
	chip.Visible = not Util.isPhone() -- điện thoại không có phím để bấm
	return chip
end

-- Vị trí icon: chính giữa ô
local function centered(size: number): UDim2
	return UDim2.new(0.5, -size / 2, 0.5, -size / 2)
end

-- Màn cảm ứng: chạm vào ô thì như bấm phím của ô đó
local function tapSlot(slot: Frame, action: Input.Action)
	if Util.isTouch() then
		local pad = LOOK.Touch.TapPad
		Util.tapArea("Tap", slot, UDim2.fromOffset(-pad.X, -pad.Y), UDim2.new(1, pad.X * 2, 1, pad.Y * 2), function()
			Input.Tap(action)
		end)
	end
end

-- Màn cảm ứng: hai nút USE / DROP bên phải hàng ô, thay cho dòng gợi ý phím
local function buildTouchButtons(x: number): Frame
	local look = LOOK
	local t = look.Touch
	local holder = plainFrame("ItemButtons", Vector2.new(t.ButtonW * 2 + t.ButtonGap, look.SlotSize), Vector2.new(x, 0), root)
	local function add(text: string, action: Input.Action, color: Color3, left: number): TextButton
		local b = Util.tapArea(action, holder, UDim2.fromOffset(left, 0), UDim2.fromOffset(t.ButtonW, look.SlotSize), function()
			Input.Tap(action)
		end)
		b.BackgroundColor3 = color
		b.BackgroundTransparency = t.Transparency
		b.AutoButtonColor = true -- sẫm lại lúc chạm
		b.Font = look.Font
		b.TextSize = t.TextSize
		b.TextColor3 = look.TextColor
		b.Text = text
		corner(b, look.SlotCorner)
		return b
	end
	touchUse = add("USE", "UseItem", t.UseColor, 0)
	add("DROP", "Drop", t.DropColor, t.ButtonW + t.ButtonGap)
	return holder
end

local function buildFlashlight(x: number)
	local look = LOOK
	local slot = plainFrame("Flashlight", Vector2.new(look.SlotSize, look.SlotSize), Vector2.new(x, 0), root)
	lightBg, lightStroke = slotBackground(slot)

	if look.BeamImage ~= "" then
		local beam = Instance.new("ImageLabel")
		beam.Name = "Beam"
		beam.Image = look.BeamImage
		beam.BackgroundTransparency = 1
		beam.Size = UDim2.fromOffset(look.IconSize, look.IconSize)
		beam.Position = centered(look.IconSize)
		beam.ZIndex = 2
		beam.Visible = false
		beam.Parent = slot
		lightBeam = beam
	end

	if look.FlashlightOffImage ~= "" then
		-- Hai ảnh chồng khít, bật/tắt bằng Visible để đổi trạng thái không bị nháy lúc tải ảnh
		local function icon(name: string, image: string): ImageLabel
			local img = Instance.new("ImageLabel")
			img.Name = name
			img.Image = image
			img.BackgroundTransparency = 1
			img.Size = UDim2.fromOffset(look.IconSize, look.IconSize)
			img.Position = centered(look.IconSize)
			img.ZIndex = 3
			img.Parent = slot
			return img
		end
		lightIcon = icon("IconOff", look.FlashlightOffImage)
		if look.FlashlightOnImage ~= "" then
			local onIcon = icon("IconOn", look.FlashlightOnImage)
			onIcon.Visible = false
			lightOnIcon = onIcon
		end
	else
		local icon = Instance.new("TextLabel") -- tạm: emoji đèn pin
		icon.Name = "Icon"
		icon.Text = "🔦"
		icon.TextSize = 26
		icon.BackgroundTransparency = 1
		icon.Size = UDim2.fromOffset(look.IconSize, look.IconSize)
		icon.Position = centered(look.IconSize)
		icon.ZIndex = 3
		icon.Parent = slot
		lightIcon = icon
	end

	-- 5 vạch pin dưới ô, cả dải dài bằng ô
	local b = look.Battery
	local total = look.SlotSize - 2 * b.BackPad
	local w = (total - (b.Segments - 1) * b.Gap) / b.Segments
	local left = b.BackPad
	local y = look.SlotSize + b.BelowGap + b.BackPad
	local back = plainFrame("BatteryBack", Vector2.new(look.SlotSize, b.H + 2 * b.BackPad), Vector2.new(0, y - b.BackPad), slot)
	back.BackgroundColor3 = Color3.new(0, 0, 0)
	back.BackgroundTransparency = b.BackTransparency
	back.ZIndex = 2
	corner(back, 2)
	for i = 1, b.Segments do
		local seg = plainFrame("Battery" .. i, Vector2.new(w, b.H), Vector2.new(left + (i - 1) * (w + b.Gap), y), slot)
		seg.BackgroundTransparency = 0
		seg.BackgroundColor3 = b.Colors[1].color
		seg.ZIndex = 3
		corner(seg, 1)
		segments[i] = seg
	end

	keyChip("F", slot, UDim2.fromOffset(look.Key.Offset.X, look.Key.Offset.Y), Vector2.new(0.5, 0.5))
	tapSlot(slot, "Flashlight")
end

local function buildItemSlot(key: string, keyText: string, x: number): ItemSlot
	local look = LOOK
	local frame = plainFrame(key, Vector2.new(look.SlotSize, look.SlotSize), Vector2.new(x, 0), root)
	local bump = Instance.new("UIScale")
	bump.Parent = frame
	local bg, stroke = slotBackground(frame)

	local icon = Instance.new("ImageLabel")
	icon.Name = "Icon"
	icon.BackgroundTransparency = 1
	icon.ScaleType = Enum.ScaleType.Fit -- giữ đúng tỉ lệ ảnh, không bao giờ bị méo
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.Size = UDim2.fromOffset(look.IconSize + 6, look.IconSize + 6)
	icon.ZIndex = 3
	icon.Visible = false
	icon.Parent = frame
	local iconScale = Instance.new("UIScale")
	iconScale.Parent = icon

	-- Chữ tắt thay icon khi chưa có ảnh (nằm trong icon để thu nhỏ cùng)
	local label = Instance.new("TextLabel")
	label.Name = "Placeholder"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.FontFace = look.NameFont
	label.TextSize = look.PlaceholderTextSize
	label.TextColor3 = look.TextColor
	label.TextStrokeTransparency = look.TextStrokeTransparency
	label.ZIndex = 4
	label.Parent = icon

	-- Tên đồ hiện phía trên ô vài giây lúc vừa nhặt
	local nameTag = Instance.new("TextLabel")
	nameTag.Name = "PickupName"
	nameTag.BackgroundTransparency = 1
	nameTag.AnchorPoint = Vector2.new(0.5, 1)
	nameTag.Position = UDim2.new(0.5, 0, 0, -12) -- cao hơn ô phím ở góc trên
	nameTag.Size = UDim2.fromOffset(420, 26) -- đủ cho dòng báo dài ("Đứng gần cửa cần chìa để dùng")
	nameTag.FontFace = look.NameFont
	nameTag.TextSize = look.PickupNameSize
	nameTag.TextColor3 = look.TextColor
	nameTag.TextStrokeTransparency = look.TextStrokeTransparency
	nameTag.TextTransparency = 1
	nameTag.ZIndex = 4
	nameTag.Parent = frame

	keyChip(keyText, frame, UDim2.fromOffset(look.Key.Offset.X, look.Key.Offset.Y), Vector2.new(0.5, 0.5))
	tapSlot(frame, key :: any)

	-- Viền ô đang chọn
	local ring = Instance.new("Frame")
	ring.Name = "Selected"
	ring.BackgroundTransparency = 1
	ring.Size = UDim2.fromScale(1, 1)
	ring.ZIndex = 2
	ring.Visible = false
	ring.Parent = bg -- nằm trong nền để phóng cùng nền
	corner(ring, look.SlotCorner)
	local ringStroke = Instance.new("UIStroke")
	ringStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	ringStroke.Color = look.SelectColor
	ringStroke.Thickness = look.SelectThickness
	ringStroke.Parent = ring
	local selectScale = Instance.new("UIScale")
	selectScale.Parent = bg

	return {
		key = key,
		frame = frame,
		bg = bg,
		stroke = stroke,
		icon = icon,
		label = label,
		iconScale = iconScale,
		bump = bump,
		nameTag = nameTag,
		ring = ring,
		selectScale = selectScale,
		baseY = 0,
		current = "",
		nameUntil = 0,
	}
end

local function shortCode(id: string): string
	return string.upper(string.sub(id, 1, 3))
end

-- Đèn thật đang sáng không (đèn server trên đầu nhân vật); chập hay chớp pin yếu thì tắt
local function lightLit(): boolean?
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local attachment = head and head:FindFirstChild("FlashlightAttachment")
	local hotspot = attachment and attachment:FindFirstChild("Hotspot")
	if hotspot and hotspot:IsA("Light") then
		return hotspot.Enabled
	end
	return nil
end

local function renderFlashlight(now: number)
	local look = LOOK
	local rawBattery = player:GetAttribute("Battery")
	local battery = if type(rawBattery) == "number" then math.clamp(rawBattery, 0, 1) else 1
	local on = player:GetAttribute("FlashlightOn") == true
	local lit = lightLit()
	local shining = on and (lit == nil or lit)

	-- Icon: đèn sáng thì hiện flash_on; tắt, chập hay chớp thì flash_off. Đang bật mà đèn tắt (chập, chớp) thì giật nhẹ
	local onIcon = lightOnIcon
	if onIcon then
		onIcon.Visible = shining
		lightIcon.Visible = not shining
	elseif lightIcon:IsA("ImageLabel") then
		lightIcon.ImageTransparency = 0
	elseif lightIcon:IsA("TextLabel") then
		lightIcon.TextTransparency = if shining then 0 else look.IconOffTransparency
	end
	local shake = if on and not shining then Vector2.new(jitter:NextNumber(-1.5, 1.5), jitter:NextNumber(-1.5, 1.5)) else Vector2.zero
	local position = UDim2.new(0.5, -look.IconSize / 2 + shake.X, 0.5, -look.IconSize / 2 + shake.Y)
	lightIcon.Position = position
	if onIcon then
		onIcon.Position = position
	end
	local beam = lightBeam
	if beam then
		beam.Visible = shining
	end
	if lightStroke then
		lightStroke.Color = if shining then look.OnStrokeColor else look.TextColor
		lightStroke.Transparency = if shining then 0.4 else look.SlotStrokeTransparency
	end

	-- Vạch pin
	local b = look.Battery
	local low = battery < Config.Flashlight.LowThreshold
	local stops = b.Colors
	local color = stops[#stops].color
	if battery >= stops[1].at then
		color = stops[1].color
	else
		for i = 1, #stops - 1 do
			local hi, lo = stops[i], stops[i + 1]
			if battery >= lo.at then
				color = lo.color:Lerp(hi.color, (battery - lo.at) / (hi.at - lo.at))
				break
			end
		end
	end
	local blinkOff = low and math.floor(now * b.LowBlinkPerSecond * 2) % 2 == 1
	-- Mỗi vạch sáng theo phần pin của nó: vạch đầy thì rõ hẳn, vạch đang tụt thì mờ dần
	local exact = battery * b.Segments
	for i, seg in segments do
		local fill = if blinkOff then 0 else math.clamp(exact - (i - 1), 0, 1)
		seg.BackgroundColor3 = color
		seg.BackgroundTransparency = b.OffTransparency * (1 - fill)
	end
end

local function itemValue(key: string): string
	if LOOK.DemoItems then
		return demoItems[key] or ""
	end
	local value = player:GetAttribute(key)
	return if type(value) == "string" then value else ""
end

local function renderItem(slot: ItemSlot, now: number, dt: number)
	local look = LOOK
	local value = itemValue(slot.key)
	if value ~= slot.current then
		local previous = slot.current
		slot.current = value
		if value ~= "" then
			-- Nhặt đồ: hiện icon, ô nảy, tên đồ hiện phía trên
			local image = look.ItemIcons[value] or ""
			slot.icon.Image = image
			slot.label.Text = if image == "" then shortCode(value) else ""
			slot.icon.Visible = true
			slot.iconScale.Scale = 1
			slot.bump.Scale = look.PickupBump
			tween(slot.bump, 0.3, { Scale = 1 }, 0, Enum.EasingStyle.Back)
			slot.nameTag.Text = look.ItemNames[value] or value
			slot.nameUntil = now + look.PickupNameSeconds
		elseif previous ~= "" then
			-- Dùng hoặc bỏ đồ: icon thu nhỏ rồi ẩn
			tween(slot.iconScale, look.UseSeconds, { Scale = 0 }).Completed:Connect(function()
				if slot.current == "" then
					slot.icon.Visible = false
				end
			end)
		end
	end

	local empty = slot.current == ""
	local bg = slot.bg
	if bg:IsA("Frame") then
		bg.BackgroundTransparency = approach(bg.BackgroundTransparency, if empty then look.EmptyTransparency else look.SlotTransparency, 10, dt)
	elseif bg:IsA("ImageLabel") then
		bg.ImageTransparency = approach(bg.ImageTransparency, if empty then look.EmptyImageTransparency else 0, 10, dt)
	end
	local showName = now < slot.nameUntil
	slot.nameTag.TextTransparency = approach(slot.nameTag.TextTransparency, if showName then 0 else 1, 8, dt)
	slot.nameTag.TextStrokeTransparency = 1 - (1 - look.TextStrokeTransparency) * (1 - slot.nameTag.TextTransparency)
end

-- Đồ giả: lần lượt nhặt từng món trong ItemIcons vào ô 1 rồi ô 2, dùng/bỏ, lặp lại (để xem đủ mọi icon)
local function runDemoItems()
	local codes: { string } = {}
	for code in LOOK.ItemIcons do
		table.insert(codes, code)
	end
	table.sort(codes)
	task.spawn(function()
		local index = 0
		local function nextCode(): string
			index = index % #codes + 1
			return codes[index]
		end
		while true do
			demoItems.Item1 = nextCode() -- nhặt vào ô 1
			task.wait(2.5)
			demoItems.Item2 = nextCode() -- nhặt vào ô 2
			task.wait(2.5)
			demoItems.Item1 = "" -- dùng đồ ô 1
			task.wait(1.5)
			demoItems.Item2 = "" -- bỏ đồ ô 2
			task.wait(1.5)
		end
	end)
end

-- Thử cỡ hotbar ngay trong lúc chơi: /hotbar 1.45 (chỉ đổi trong lượt chơi này, chốt số rồi ghi vào LOOK.Scale)
local scaledItem: Util.ScaledItem? = nil

local function applySize(size: number)
	local item = scaledItem
	local camera = workspace.CurrentCamera
	if item == nil or camera == nil then
		return
	end
	item.size = size
	-- tính giống HUD/init.updateScale để đổi ngay, không chờ đổi cỡ cửa sổ
	local view = camera.ViewportSize
	local fit = math.min(view.X / Util.DesignSize.X, view.Y / Util.DesignSize.Y)
	local k = math.clamp(fit, item.minScale, Util.MaxScale) * size
	item.scale.Scale = k
	item.frame.Position = UDim2.new(item.screenPoint.X, item.offset.X * k, item.screenPoint.Y, item.offset.Y * k)
end

function Hotbar.Build(ctx: Util.Context)
	local look = LOOK
	local width = look.SlotSize * 3 + look.SlotGap + look.FlashlightGap
	local batteryHeight = look.Battery.BelowGap + look.Battery.H + 2 * look.Battery.BackPad
	root = plainFrame("Hotbar", Vector2.new(width, look.SlotSize + batteryHeight), Vector2.zero, ctx.gui)
	root.AnchorPoint = look.AnchorPoint
	root.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	local scale = Instance.new("UIScale")
	scale.Parent = root
	scaledItem = { frame = root, scale = scale, screenPoint = look.ScreenPoint, offset = look.Offset, minScale = if Util.isPhone() then look.Touch.MinScale else look.MinScale, size = look.Scale }
	ctx.addScaled(scaledItem :: Util.ScaledItem)

	buildFlashlight(0)
	local itemX = look.SlotSize + look.FlashlightGap
	table.insert(itemSlots, buildItemSlot("Item1", "1", itemX))
	table.insert(itemSlots, buildItemSlot("Item2", "2", itemX + look.SlotSize + look.SlotGap))

	-- Gợi ý bên phải hàng ô, hai dòng: "[Chuột trái] dùng" và "[G] bỏ"; chỉ hiện khi ô đang chọn có đồ
	local rowH = look.Key.H
	local hintH = rowH * 2 + look.HintRowGap
	dropHint = plainFrame("ItemHints", Vector2.new(140, hintH), Vector2.new(width + 16, look.SlotSize / 2), root) -- cách xa hơn để ô đang chọn (phóng to) không đè
	dropHint.AnchorPoint = Vector2.new(0, 0.5) -- phóng quanh mép trái, giữa chiều cao
	local dropScale = Instance.new("UIScale")
	dropScale.Scale = look.DropHintScale
	dropScale.Parent = dropHint
	local function hintRow(key: string, text: string, y: number)
		local keyWidth = math.max(look.Key.W, (utf8.len(key) or #key) * 8 + 10) -- ô phím dài theo chữ ("Chuột trái")
		keyChip(key, dropHint, UDim2.fromOffset(0, y), Vector2.zero, keyWidth)
		local hint = Instance.new("TextLabel")
		hint.BackgroundTransparency = 1
		hint.Position = UDim2.fromOffset(keyWidth + 6, y)
		hint.Size = UDim2.fromOffset(60, rowH)
		hint.FontFace = look.NameFont
		hint.TextSize = look.DropHintSize
		hint.TextXAlignment = Enum.TextXAlignment.Left
		hint.TextColor3 = look.TextColor
		hint.TextStrokeTransparency = look.TextStrokeTransparency
		hint.Text = text
		hint.Parent = dropHint
	end
	hintRow(look.UseKey, look.UseHint, 0)
	hintRow(look.DropKey, look.DropHint, rowH + look.HintRowGap)
	if Util.isTouch() then
		dropHint:Destroy()
		dropHint = buildTouchButtons(width + 16)
	end
	dropHint.Visible = false
	for _, slot in itemSlots do
		slot.baseY = slot.frame.Position.Y.Offset
	end
end

function Hotbar.Start(_ctx: Util.Context)
	-- ItemService báo dùng không được (pin còn đầy, không có ai để cứu…): hiện trên ô đang chọn
	Net.OnClient("Fx", function(kind: any, text: any)
		if kind ~= "ItemNotice" or typeof(text) ~= "string" then
			return
		end
		local slot = itemSlots[Items.Selected() or 1]
		if slot then
			slot.nameTag.Text = text
			slot.nameUntil = os.clock() + Config.Items.NoticeSeconds
		end
	end)
	if LOOK.DemoItems then
		runDemoItems()
	end
	if LOOK.SizeCommand then
		local command = Instance.new("TextChatCommand")
		command.Name = "HotbarSizeCommand"
		command.PrimaryAlias = "/hotbar"
		command.Triggered:Connect(function(_source: TextSource, message: string)
			local value = tonumber(string.match(message, "^%S+%s+([%d%.]+)") or "")
			if value == nil or value <= 0 or value > 4 then
				print(`[Hotbar] Dùng: /hotbar <hệ số>, ví dụ /hotbar 1.45 · hiện tại {scaledItem and scaledItem.size or LOOK.Scale}`)
				return
			end
			applySize(value)
			local camera = workspace.CurrentCamera
			local view = if camera then camera.ViewportSize else Vector2.zero
			print(string.format("[Hotbar] Scale = %s → ô khoảng %d px ở 1080p (màn hiện tại %dx%d)", tostring(value), math.floor(LOOK.SlotSize * value + 0.5), view.X, view.Y))
		end)
		command.Parent = TextChatService
	end
end

function Hotbar.Render(dt: number, now: number)
	renderFlashlight(now)
	local look = LOOK
	local selected = if LOOK.DemoItems then nil else Items.Selected()
	local showHints = false
	for i, slot in itemSlots do
		renderItem(slot, now, dt)
		local isSelected = selected == i
		slot.ring.Visible = isSelected
		local target = if isSelected then look.SelectScale else 1
		slot.selectScale.Scale = approach(slot.selectScale.Scale, target, 14, dt)
		local lift = if isSelected then look.SelectLift else 0
		local y = approach(slot.baseY - slot.frame.Position.Y.Offset, lift, 14, dt)
		slot.frame.Position = UDim2.new(slot.frame.Position.X, UDim.new(0, slot.baseY - y))
		if isSelected and slot.current ~= "" then
			showHints = true
		end
	end
	-- Ôm bóng rổ (Player/Basketball): không ô đồ nào được chọn, nhưng ném / thả bóng vẫn dùng UseItem / Drop
	local use = touchUse
	if use then
		local ball = player:GetAttribute("CarryBall") == true
		use.Text = if ball then "THROW" else "USE"
		showHints = showHints or ball
	end
	dropHint.Visible = showHints
end

return Hotbar
