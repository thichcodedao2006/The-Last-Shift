--!strict
-- Controllers/Presentation/HUD/Teammates (cụm K7 Trình bày, phía client)
-- Phần 5 · Đồng đội (hàng ngang ngay dưới thanh Sanity, canh phải theo mép Sanity, tối đa 3 người)
--   Mỗi ô rộng cố định: avatar tròn nhỏ ở trên, tên ngắn canh giữa bên dưới (cắt bằng "…" để không đè ô bên cạnh).
--   Avatar là chân dung role dựng từ model 3D khối (Attribute Role → LOOK.RolePortraits); mỗi role một người, không trùng.
--   Chưa có role (hoặc mã role lạ) thì hiện chân dung Bảo vệ (LOOK.DefaultPortrait);
--   chữ cái đầu tên trên nền màu riêng chỉ còn hiện khi để trống cả hai ảnh.
--   Viền quanh avatar đổi màu theo sanity của người đó (mốc Config.Sanity.Tiers, cùng màu với phần Sanity),
--   vành chuyển sang mức tệ hơn (xanh → vàng, vàng → đỏ) thì phồng lên một nhịp.
--   Ngất (State = Downed): avatar mờ, phủ tối, giữa avatar đếm ngược số giây còn lại (DownedUntil, giờ server);
--   dưới 10 giây thì số chuyển đỏ. Chết: phủ tối, dấu ✕, viền xám, tên mờ.
--   Đọc Attribute trên Player của từng đồng đội: Role, Sanity, MaxSanity, State, DownedUntil (đều có trong contract).
--   Viền và nền là ảnh vẽ trong Figma (100×100, hiển thị 50×50): mate_bg nền tròn tối, mate_ring vành trắng có 4 khe,
--   code nhuộm vành theo màu sanity bằng ImageColor3.
--   LOOK.Demo = true để hiện 3 đồng đội giả khi thử một mình trong Studio.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(script.Parent.Util)

local plainFrame = Util.plainFrame
local tween = Util.tween

local player = Players.LocalPlayer

local Teammates = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080 trong Figma), không phải số cân bằng game
local LOOK = {
	-- Ghim góc trên phải của hàng vào góc trên phải màn hình, ngay dưới thanh Sanity (Sanity: Offset (-14, 12), cao 40).
	-- MinScale phải bằng của Sanity để hai phần co giãn cùng tỉ lệ và luôn thẳng mép.
	AnchorPoint = Vector2.new(1, 0),
	ScreenPoint = Vector2.new(1, 0),
	Offset = Vector2.new(-14, 60),
	MinScale = 0.5,
	Scale = 1.2, -- phóng cả phần; phải bằng Scale của Sanity để hàng avatar vẫn nằm ngay dưới và thẳng mép
	MaxSlots = 3,
	SlotWidth = 72, -- mỗi ô rộng cố định, tên không bao giờ tràn sang ô bên cạnh
	SlotHeight = 76,
	RingImage = "rbxassetid://132762953642029", -- mate_ring: vành trắng dày 6/100, 4 khe, code nhuộm màu
	BgImage = "rbxassetid://101396768730822", -- mate_bg: nền tròn tối đường kính 88/100
	Frame = 50, -- cả cụm vành + nền (ảnh 100×100 vẽ gấp đôi)
	Avatar = 45, -- đường kính ảnh, nằm giữa lỗ của vành (80/100 trong Figma)
	LossPulse = { Seconds = 0.35, Scale = 1.1 }, -- vành tụt xuống mức thấp hơn (đổi màu) thì phồng lên một nhịp; Scale = 1 là tắt
	NameFont = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	NameSize = 14,
	NameMaxChars = 8,
	NameGap = 6, -- khoảng giữa viền avatar và tên
	TextColor = Color3.fromRGB(255, 255, 255),
	TextStrokeTransparency = 0.3,
	-- Chân dung role 256×256 (thư mục RolePortraits). Khoá phải trùng mã role trong Attribute Role
	RolePortraits = {
		ThayCung = "rbxassetid://78431365439440",
		BayCho = "rbxassetid://120299198269454",
		Takudo = "rbxassetid://86708516967812",
		Mario = "rbxassetid://101480217781004",
	} :: { [string]: string },
	DefaultPortrait = "rbxassetid://118545205340489", -- Bảo vệ: người chưa có role; để "" thì dùng chữ cái đầu tên
	InitialSize = 18,
	InitialColors = { -- nền chữ cái đầu, mỗi người một màu theo UserId
		Color3.fromRGB(70, 92, 125),
		Color3.fromRGB(112, 78, 120),
		Color3.fromRGB(78, 112, 92),
		Color3.fromRGB(125, 96, 68),
	},
	Colors = { -- màu viền theo sanity, cùng bộ màu với phần Sanity
		High = Color3.fromRGB(63, 207, 90),
		Mid = Color3.fromRGB(242, 211, 58),
		Low = Color3.fromRGB(255, 74, 58),
		Dead = Color3.fromRGB(120, 120, 120),
	},
	ColorSpeed = 6, -- viền đổi màu mượt
	FillSpeed = 8, -- (Thành 02/12) vành sanity rút dần theo chiều kim đồng hồ, chạy mượt tới số mới
	TrackTransparency = 0.82, -- phần vành đã mất vẫn hiện mờ để thấy còn bao nhiêu
	Downed = {
		AvatarTransparency = 0.6,
		OverlayTransparency = 0.45,
		CountdownSize = 18,
		UrgentSeconds = 10, -- dưới chừng này giây thì số đếm chuyển đỏ
		UrgentColor = Color3.fromRGB(255, 74, 58),
	},
	Dead = {
		AvatarTransparency = 0.75,
		OverlayTransparency = 0.35,
		Mark = "✕",
		NameTransparency = 0.5,
	},
	SlideY = 12, -- ô mới hạ xuống từ phía trên bao xa
	MoveSeconds = 0.3,
	Demo = false, -- true: hiện 3 đồng đội giả để chỉnh giao diện. false (Thành 02/12): người chơi thật, đọc Sanity, State… trên Player
}

type Source = { key: string, displayName: string, userId: number, inst: Instance }
type Slot = {
	source: Source,
	frame: Frame,
	ring: ImageLabel, -- vành mờ phía sau (phần đã mất)
	ringHalves: { ImageLabel }, -- nửa phải, nửa trái của vành đầy, cắt bằng UIGradient
	ringGrads: { UIGradient },
	fill: number, -- 0–1 đang hiện (chạy dần tới sanity / MaxSanity)
	ringScale: UIScale,
	portrait: ImageLabel,
	initial: TextLabel,
	overlay: Frame,
	countdown: TextLabel,
	name: TextLabel,
	color: Color3,
	tier: number?, -- mức sanity lần trước: 3 xanh, 2 vàng, 1 đỏ
	pulseUntil: number,
}

local root: Frame
local slots: { Slot } = {}
local rosterDirty = true
local demoFolder: Folder? = nil

local function circle(inst: GuiObject)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = inst
end

-- Cắt tên dài theo số ký tự (đúng với chữ có dấu)
local function shortName(text: string): string
	local length = utf8.len(text) or #text
	if length <= LOOK.NameMaxChars then
		return text
	end
	local cut = utf8.offset(text, LOOK.NameMaxChars) or #text
	return string.sub(text, 1, cut - 1) .. "…"
end

local function firstLetter(text: string): string
	local nextChar = utf8.offset(text, 2) or (#text + 1)
	return string.upper(string.sub(text, 1, nextChar - 1))
end

local function textLabel(name: string, size: number, parent: Instance): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.FontFace = LOOK.NameFont
	t.TextSize = size
	t.TextColor3 = LOOK.TextColor
	t.TextStrokeTransparency = LOOK.TextStrokeTransparency
	t.Parent = parent
	return t
end

local function makeSlot(source: Source): Slot
	local look = LOOK
	local frame = plainFrame("Mate_" .. source.key, Vector2.new(look.SlotWidth, look.SlotHeight), Vector2.zero, root)

	-- Cụm avatar: nền tối (mate_bg) → ảnh ở giữa → vành sanity (mate_ring) phủ trên cùng
	local holder = plainFrame("Avatar", Vector2.new(look.Frame, look.Frame), Vector2.new((look.SlotWidth - look.Frame) / 2, 0), frame)

	local bg = Instance.new("ImageLabel")
	bg.Name = "Bg"
	bg.Image = look.BgImage
	bg.BackgroundTransparency = 1
	bg.Size = UDim2.fromScale(1, 1)
	bg.ZIndex = 1
	bg.Parent = holder

	local inset = (look.Frame - look.Avatar) / 2
	local inner = plainFrame("Inner", Vector2.new(look.Avatar, look.Avatar), Vector2.new(inset, inset), holder)
	inner.ZIndex = 2

	-- Vành sanity: một vành mờ phía sau (phần đã mất), phía trên là vành đầy cắt làm hai nửa. Mỗi nửa là ảnh vành
	-- cỡ thật trong khung cắt (ClipsDescendants) và một UIGradient trong suốt nửa này, rõ nửa kia; xoay gradient thì
	-- đường cắt quay quanh tâm: phần mất bắt đầu từ đỉnh, lan theo chiều kim đồng hồ.
	local ringBox = plainFrame("RingBox", Vector2.new(look.Frame, look.Frame), Vector2.zero, holder)
	ringBox.ZIndex = 3
	local ringScale = Instance.new("UIScale")
	ringScale.Parent = ringBox
	local function ringImage(name: string, parent: Instance, x: number): ImageLabel
		local img = Instance.new("ImageLabel")
		img.Name = name
		img.Image = look.RingImage
		img.ImageColor3 = look.Colors.High
		img.BackgroundTransparency = 1
		img.Size = UDim2.fromOffset(look.Frame, look.Frame)
		img.Position = UDim2.fromOffset(x, 0)
		img.ZIndex = 3
		img.Parent = parent
		return img
	end
	local ring = ringImage("Ring", ringBox, 0)
	ring.ImageTransparency = look.TrackTransparency
	local halves: { ImageLabel } = {}
	local grads: { UIGradient } = {}
	local cut = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(0.501, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	for i, side in { "Right", "Left" } do
		local clip = plainFrame("Clip" .. side, Vector2.new(look.Frame / 2, look.Frame), Vector2.new(if i == 1 then look.Frame / 2 else 0, 0), ringBox)
		clip.ClipsDescendants = true
		clip.ZIndex = 3
		local img = ringImage("Ring" .. side, clip, if i == 1 then -look.Frame / 2 else 0)
		local grad = Instance.new("UIGradient")
		grad.Transparency = cut
		grad.Parent = img
		halves[i] = img
		grads[i] = grad
	end

	local portrait = Instance.new("ImageLabel")
	portrait.Name = "Portrait"
	portrait.BackgroundTransparency = 1
	portrait.ScaleType = Enum.ScaleType.Crop
	portrait.Size = UDim2.fromScale(1, 1)
	portrait.Visible = false
	portrait.Parent = inner
	circle(portrait)

	local initial = textLabel("Initial", look.InitialSize, inner)
	initial.Size = UDim2.fromScale(1, 1)
	initial.Text = firstLetter(source.displayName)
	initial.BackgroundTransparency = 0
	initial.BackgroundColor3 = look.InitialColors[(math.abs(source.userId) % #look.InitialColors) + 1]
	circle(initial)

	local overlay = Instance.new("Frame")
	overlay.Name = "Overlay"
	overlay.BackgroundColor3 = Color3.new(0, 0, 0)
	overlay.BorderSizePixel = 0
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.Visible = false
	overlay.ZIndex = 2
	overlay.Parent = inner
	circle(overlay)

	local countdown = textLabel("Countdown", look.Downed.CountdownSize, inner)
	countdown.Size = UDim2.fromScale(1, 1)
	countdown.Visible = false
	countdown.ZIndex = 3

	-- Tên canh giữa dưới avatar, ô rộng cố định nên không đè sang ô bên cạnh
	local nameY = look.Frame + look.NameGap
	local name = textLabel("PlayerName", look.NameSize, frame)
	name.Text = shortName(source.displayName)
	name.TextXAlignment = Enum.TextXAlignment.Center
	name.TextTruncate = Enum.TextTruncate.AtEnd
	name.Size = UDim2.fromOffset(look.SlotWidth, look.NameSize + 4)
	name.Position = UDim2.fromOffset(0, nameY)

	return {
		source = source,
		frame = frame,
		ring = ring,
		ringHalves = halves,
		ringGrads = grads,
		fill = 1,
		ringScale = ringScale,
		portrait = portrait,
		initial = initial,
		overlay = overlay,
		countdown = countdown,
		name = name,
		color = look.Colors.High,
		tier = nil,
		pulseUntil = 0,
	}
end

-- Danh sách đồng đội: người thật (trừ mình) hoặc đồng đội giả khi Demo
local function currentSources(): { Source }
	local list: { Source } = {}
	local folder = demoFolder
	if folder then
		for _, child in folder:GetChildren() do
			local displayName = child:GetAttribute("DisplayName")
			local userId = child:GetAttribute("UserId")
			table.insert(list, {
				key = child.Name,
				displayName = if type(displayName) == "string" then displayName else child.Name,
				userId = if type(userId) == "number" then userId else 0,
				inst = child,
			})
		end
	else
		for _, p in Players:GetPlayers() do
			if p ~= player then
				table.insert(list, { key = tostring(p.UserId), displayName = p.DisplayName, userId = p.UserId, inst = p })
			end
		end
	end
	table.sort(list, function(a, b)
		return a.userId < b.userId
	end)
	return list
end

-- Dựng lại các ô khi có người vào/ra; xếp từ phải sang để hàng luôn thẳng mép phải với thanh Sanity
local function rebuild()
	rosterDirty = false
	local look = LOOK
	local sources = currentSources()
	local wanted: { [string]: boolean } = {}
	local order: { Source } = {}
	for i, source in sources do
		if i > look.MaxSlots then
			break
		end
		wanted[source.key] = true
		table.insert(order, source)
	end

	-- Ô của người đã rời: nhấc lên rồi xoá
	local kept: { [string]: Slot } = {}
	for _, slot in slots do
		if wanted[slot.source.key] then
			kept[slot.source.key] = slot
		else
			local frame = slot.frame
			tween(frame, look.MoveSeconds, { Position = UDim2.fromOffset(frame.Position.X.Offset, -look.SlideY) }).Completed:Connect(function()
				frame:Destroy()
			end)
		end
	end

	local rowWidth = look.MaxSlots * look.SlotWidth
	local left = rowWidth - #order * look.SlotWidth
	slots = {}
	for i, source in order do
		local x = left + (i - 1) * look.SlotWidth
		local slot = kept[source.key]
		if slot == nil then
			-- Ô mới hạ xuống từ phía trên
			local created = makeSlot(source)
			created.frame.Position = UDim2.fromOffset(x, -look.SlideY)
			slot = created
		end
		local s = slot :: Slot
		tween(s.frame, look.MoveSeconds, { Position = UDim2.fromOffset(x, 0) })
		table.insert(slots, s)
	end
	root.Visible = #slots > 0
end

local function sanityColor(sanity: number): Color3
	local tiers = Config.Sanity.Tiers
	if sanity >= tiers.High then
		return LOOK.Colors.High
	elseif sanity >= tiers.Mid then
		return LOOK.Colors.Mid
	end
	return LOOK.Colors.Low
end

local function renderSlot(slot: Slot, dt: number, now: number)
	local look = LOOK
	local inst = slot.source.inst
	local rawSanity = inst:GetAttribute("Sanity")
	local rawMax = inst:GetAttribute("MaxSanity")
	local sanity = if type(rawSanity) == "number" then rawSanity else (if type(rawMax) == "number" then rawMax else Config.Sanity.Max)
	local state = inst:GetAttribute("State")
	local dead = state == "Dead"
	local downed = state == "Downed"

	-- Vành: màu theo sanity
	local target = if dead then look.Colors.Dead else sanityColor(sanity)
	slot.color = slot.color:Lerp(target, math.min(1, dt * look.ColorSpeed))
	slot.ring.ImageColor3 = slot.color
	for _, half in slot.ringHalves do
		half.ImageColor3 = slot.color
	end
	-- Vành còn lại = sanity / MaxSanity. Phần mất bắt đầu từ đỉnh và lan theo chiều kim đồng hồ: vành còn lại là
	-- cung từ góc s = (1 − còn lại) × 360° (tính từ đỉnh, theo chiều kim đồng hồ) tới hết vòng.
	-- Gradient xoay r độ thì hiện cung [r + 180°, r + 360°]; mỗi nửa chỉ thấy phần của mình.
	local maxSanity = if type(rawMax) == "number" and rawMax > 0 then rawMax else Config.Sanity.Max
	local wantFill = if dead then 0 else math.clamp(sanity / maxSanity, 0, 1)
	slot.fill += (wantFill - slot.fill) * math.min(1, dt * look.FillSpeed)
	local lost = (1 - slot.fill) * 360
	slot.ringGrads[1].Rotation = math.clamp(lost, 0, 180) - 180 -- nửa phải: 0–180°
	slot.ringGrads[2].Rotation = math.clamp(lost, 180, 360) - 180 -- nửa trái: 180–360°
	-- Chỉ phồng khi tụt xuống mức tệ hơn, rỉ từng điểm trong cùng mức thì không
	local tiers = Config.Sanity.Tiers
	local tier = if sanity >= tiers.High then 3 elseif sanity >= tiers.Mid then 2 else 1
	if not dead and slot.tier ~= nil and tier < (slot.tier :: number) then
		slot.pulseUntil = now + look.LossPulse.Seconds
	end
	slot.tier = tier
	local pulse = math.clamp((slot.pulseUntil - now) / look.LossPulse.Seconds, 0, 1)
	slot.ringScale.Scale = 1 + (look.LossPulse.Scale - 1) * pulse

	-- Ảnh: chân dung role; chưa có role thì chân dung Bảo vệ; để trống cả hai thì chữ cái đầu tên
	local role = inst:GetAttribute("Role")
	local image = if type(role) == "string" then look.RolePortraits[role] or "" else ""
	if image == "" then
		image = look.DefaultPortrait
	end
	slot.portrait.Visible = image ~= ""
	if image ~= "" then
		slot.portrait.Image = image
	end
	slot.initial.Visible = image == ""

	local avatarFade = if dead then look.Dead.AvatarTransparency elseif downed then look.Downed.AvatarTransparency else 0
	slot.portrait.ImageTransparency = avatarFade
	slot.initial.TextTransparency = avatarFade
	slot.initial.BackgroundTransparency = avatarFade
	slot.overlay.Visible = dead or downed
	slot.overlay.BackgroundTransparency = if dead then look.Dead.OverlayTransparency else look.Downed.OverlayTransparency
	slot.name.TextTransparency = if dead then look.Dead.NameTransparency else 0

	-- Giữa avatar: đếm ngược khi ngất, dấu ✕ khi chết
	if downed then
		local untilTime = inst:GetAttribute("DownedUntil")
		local left = if type(untilTime) == "number" then untilTime - workspace:GetServerTimeNow() else 0
		slot.countdown.Visible = true
		slot.countdown.Text = tostring(math.max(0, math.ceil(left)))
		slot.countdown.TextColor3 = if left <= look.Downed.UrgentSeconds then look.Downed.UrgentColor else look.TextColor
	elseif dead then
		slot.countdown.Visible = true
		slot.countdown.Text = look.Dead.Mark
		slot.countdown.TextColor3 = look.Colors.Dead
	else
		slot.countdown.Visible = false
	end
end

-- Đồng đội giả: một người tụt sanity dần, một người ngất rồi được cứu, một người trốn rồi chết
local function runDemo()
	local folder = Instance.new("Folder")
	folder.Name = "TeammatesDemo"
	demoFolder = folder
	local function mate(id: string, displayName: string, userId: number, role: string?): Configuration
		local c = Instance.new("Configuration")
		c.Name = id
		c:SetAttribute("DisplayName", displayName)
		c:SetAttribute("UserId", userId)
		if role then
			c:SetAttribute("Role", role)
		end
		c:SetAttribute("MaxSanity", Config.Sanity.Max)
		c.Parent = folder
		return c
	end
	local a = mate("A", "Minh", 101, "Mario")
	local b = mate("B", "Khoa_TheGuard", 102, "Takudo")
	local c = mate("C", "Linh", 103)
	rosterDirty = true
	task.spawn(function()
		local roleCycle = { "ThayCung", "BayCho", false } -- người C lần lượt mang Thầy Cúng, Bảy Chọ, rồi chưa có role (Bảo vệ)
		local round = 0
		while true do
			round = round % #roleCycle + 1
			c:SetAttribute("Role", roleCycle[round] or nil)
			a:SetAttribute("Sanity", 100)
			a:SetAttribute("State", "Alive")
			b:SetAttribute("Sanity", 60)
			b:SetAttribute("State", "Alive")
			c:SetAttribute("Sanity", 25)
			c:SetAttribute("State", "Hiding")
			task.wait(2)
			for _ = 1, 20 do
				a:SetAttribute("Sanity", (a:GetAttribute("Sanity") :: number) - 4)
				task.wait(0.5)
			end
			b:SetAttribute("State", "Downed")
			b:SetAttribute("DownedUntil", workspace:GetServerTimeNow() + 15)
			task.wait(15)
			b:SetAttribute("State", "Alive")
			b:SetAttribute("Sanity", 30)
			task.wait(2)
			c:SetAttribute("State", "Dead")
			c:SetAttribute("Sanity", 0)
			task.wait(6)
		end
	end)
end

function Teammates.Build(ctx: Util.Context)
	local look = LOOK
	root = plainFrame("Teammates", Vector2.new(look.MaxSlots * look.SlotWidth, look.SlotHeight), Vector2.zero, ctx.gui)
	root.AnchorPoint = look.AnchorPoint
	root.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	root.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = root
	ctx.addScaled({ frame = root, scale = scale, screenPoint = look.ScreenPoint, offset = look.Offset, minScale = look.MinScale, size = look.Scale })
end

function Teammates.Start(_ctx: Util.Context)
	if LOOK.Demo then
		runDemo()
	else
		Players.PlayerAdded:Connect(function()
			rosterDirty = true
		end)
		Players.PlayerRemoving:Connect(function()
			-- Lúc sự kiện chạy người đó vẫn còn trong danh sách, nên đợi một nhịp
			task.defer(function()
				rosterDirty = true
			end)
		end)
	end
end

function Teammates.Render(dt: number, now: number)
	if rosterDirty then
		rebuild()
	end
	for _, slot in slots do
		renderSlot(slot, dt, now)
	end
end

return Teammates
