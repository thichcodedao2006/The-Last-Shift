--!strict
-- Controllers/Presentation/HUD/Stamina (cụm K7 Trình bày, phía client)
-- Phần 3 · Stamina (hình con suốt ở giữa mép dưới)
--   Ảnh vẽ trong Figma, tô trắng để code đổi màu: thân thanh và vầng sáng mờ.
--   Đầy thì dài hết màn hình, cạn dần thì cả hình co về chính giữa. Không có rãnh nền.
--   Xanh lơ khi còn nhiều, dưới 25% chuyển dần sang đỏ.
--   Nhịp thở: khi chạy thanh phồng xẹp (chỉ đổi độ dày), càng cạn càng thở nhanh. Dưới 25% thì chập chờn như đèn tuýp hỏng.
--   Đọc Attribute Stamina (0–1, MovementService ghi theo bước 1%), client làm mượt lại.
--   Chạm 0 là kiệt sức: đỏ, thở dốc, tới khi hồi đầy (giống luật bên MovementService).
local Players = game:GetService("Players")

local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local Util = require(script.Parent.Util)

local approach = Util.approach

local player = Players.LocalPlayer

local Stamina = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080 trong Figma), không phải số cân bằng game
local LOOK = {
	BarImage = "rbxassetid://109929910462155", -- con suốt trắng 1024×24
	GlowImage = "rbxassetid://97726028435877", -- vầng sáng 1024×64 (thân rộng 960 nằm giữa)
	Height = 12, -- độ dày chỗ phình nhất, px khung thiết kế
	GlowHeight = 32,
	GlowWidthRatio = 1024 / 960, -- ảnh glow rộng hơn thân thanh bên trong nó
	GlowTransparency = 0.35,
	AreaHeight = 40, -- vùng chứa thanh (đủ chỗ cho glow, nhịp thở, ngôi sao)
	BottomGap = -18, -- khoảng cách tới mép dưới; âm là hạ thấp xuống (-12: thanh còn cách mép 2 px), dương là nhấc lên
	MinScale = 0.6, -- trên điện thoại không cho thanh mảnh quá
	-- Màu theo lượng stamina; ở giữa hai mốc thì pha dần
	Colors = {
		{ at = 1.0, color = Color3.fromRGB(120, 235, 255) },
		{ at = 0.25, color = Color3.fromRGB(60, 180, 240) },
		{ at = 0.17, color = Color3.fromRGB(255, 150, 40) },
		{ at = 0.08, color = Color3.fromRGB(255, 55, 40) },
	},
	ExhaustedColor = Color3.fromRGB(255, 38, 28),
	ExhaustedMinWidth = 0.04, -- kiệt sức vẫn còn một vạch đỏ ngắn ở giữa
	Smooth = 12, -- càng lớn thanh bám số càng sát
	ActiveSeconds = 0.4,
	HideWhenFull = true,
	HideDelay = 1.2, -- đầy bao lâu thì bắt đầu mờ (giây)
	FadeSpeed = 4,
	Breath = {
		Amount = 0.15, -- dày mỏng ±15%
		ExhaustedAmount = 0.3,
		RateFull = 0.45, -- nhịp thở mỗi giây khi còn đầy
		RateLow = 1.4, -- khi gần cạn
		RateExhausted = 2,
		FadeIn = 3, -- nhịp thở mạnh dần khi bắt đầu chạy
		FadeOut = 0.8, -- và lắng dần khi nghỉ
	},
	Flicker = {
		Below = 0.25,
		PerSecondHigh = 0.6, -- ngay dưới mốc: thỉnh thoảng mới chớp
		PerSecondLow = 6, -- sát 0: chớp dày
		PerSecondExhausted = 9,
		ExhaustedUntil = 0.1, -- kiệt sức: chập liên tục tới khi hồi được 10%
		MinSeconds = 0.05,
		MaxSeconds = 0.08,
		Dim = 0.75, -- lúc chớp thì mờ đi bao nhiêu
	},
}

-- Stamina
local staminaRoot: Frame
local staminaBar: ImageLabel
local staminaGlow: ImageLabel
local staminaK = 1 -- tỉ lệ màn hình, cập nhật trong updateScale
local staminaShown = 1 -- giá trị đang vẽ, đuổi theo Attribute cho mượt
local staminaAlpha = 1 -- 0 = ẩn hẳn, 1 = hiện rõ
local staminaFullFor = 0
local staminaLastRaw = 1
local staminaChangedAt = -math.huge
local staminaDraining = false
local exhausted = false
local breathPhase = 0
local breathStrength = 0
local flickerUntil = 0
local staminaRandom = Random.new()

local function build(ctx: Util.Context)
	local look = LOOK

	-- Vùng trong suốt rộng hết màn hình ở mép dưới; mọi phần đều ghim vào đường giữa của vùng này
	staminaRoot = Instance.new("Frame")
	staminaRoot.Name = "Stamina"
	staminaRoot.AnchorPoint = Vector2.new(0.5, 1)
	staminaRoot.Position = UDim2.fromScale(0.5, 1)
	staminaRoot.Size = UDim2.new(1, 0, 0, look.AreaHeight)
	staminaRoot.BackgroundTransparency = 1
	staminaRoot.Parent = ctx.gui

	local function image(name: string, id: string, z: number): ImageLabel
		local img = Instance.new("ImageLabel")
		img.Name = name
		img.Image = id
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.BackgroundTransparency = 1
		img.ScaleType = Enum.ScaleType.Stretch
		img.ZIndex = z
		img.Parent = staminaRoot
		return img
	end

	staminaGlow = image("Glow", look.GlowImage, 1)
	staminaBar = image("Bar", look.BarImage, 2)
end

local function staminaColor(value: number): Color3
	local stops = LOOK.Colors
	if value >= stops[1].at then
		return stops[1].color
	end
	for i = 1, #stops - 1 do
		local hi, lo = stops[i], stops[i + 1]
		if value >= lo.at then
			return lo.color:Lerp(hi.color, (value - lo.at) / (hi.at - lo.at))
		end
	end
	return stops[#stops].color
end

local function render(dt: number, now: number)
	local look = LOOK
	local raw = player:GetAttribute("Stamina")
	local target = if type(raw) == "number" then math.clamp(raw, 0, 1) else 1

	-- Đang chạy hay đang hồi: server ghi theo bước 1% nên nhìn lần đổi gần nhất
	if target ~= staminaLastRaw then
		staminaDraining = target < staminaLastRaw
		staminaChangedAt = now
		staminaLastRaw = target
	end
	local active = now - staminaChangedAt < look.ActiveSeconds

	-- Kiệt sức: chạm 0 thì khoá tới khi hồi tới RestRatio của nhân vật (thường là đầy), giống MovementService
	local role = player:GetAttribute("Role")
	local stats = if type(role) == "string" then Config.Roles[role] else nil
	if target <= 0 then
		exhausted = true
	elseif target >= (if stats then stats.RestRatio or 1 else 1) then
		exhausted = false
	end

	staminaShown = approach(staminaShown, target, look.Smooth, dt)
	if math.abs(target - staminaShown) < 0.001 then
		staminaShown = target
	end
	local low = staminaShown < look.Flicker.Below
	local lowness = 1 - staminaShown -- 0 đầy → 1 cạn

	-- Hiện / ẩn: đầy một lúc thì mờ đi, dùng lại là hiện ngay
	local dead = player:GetAttribute("State") == "Dead"
	if staminaShown >= 1 and not exhausted then
		staminaFullFor += dt
	else
		staminaFullFor = 0
	end
	local wantVisible = not dead and not (look.HideWhenFull and staminaFullFor >= look.HideDelay)
	staminaAlpha = approach(staminaAlpha, if wantVisible then 1 else 0, look.FadeSpeed, dt)
	if not wantVisible and staminaAlpha < 0.01 then
		staminaAlpha = 0
	end
	staminaRoot.Visible = staminaAlpha > 0
	if not staminaRoot.Visible then
		return
	end

	-- Nhịp thở: mạnh dần khi chạy hoặc kiệt sức, lắng dần khi nghỉ
	local breath = look.Breath
	local breathing = exhausted or (active and staminaDraining)
	breathStrength = approach(breathStrength, if breathing then 1 else 0, if breathing then breath.FadeIn else breath.FadeOut, dt)
	local rate = if exhausted then breath.RateExhausted else breath.RateFull + (breath.RateLow - breath.RateFull) * lowness
	breathPhase = (breathPhase + dt * rate) % 1
	local amount = if exhausted then breath.ExhaustedAmount else breath.Amount
	local thickness = 1 + amount * breathStrength * math.sin(breathPhase * 2 * math.pi)

	-- Chập chờn: dưới 25% thỉnh thoảng chớp, càng cạn càng dày; kiệt sức thì chập liên tục lúc đầu
	local flick = look.Flicker
	local perSecond = 0
	if exhausted and staminaShown < flick.ExhaustedUntil then
		perSecond = flick.PerSecondExhausted
	elseif low and not exhausted then
		local t = 1 - staminaShown / flick.Below
		perSecond = flick.PerSecondHigh + (flick.PerSecondLow - flick.PerSecondHigh) * t
	end
	if now >= flickerUntil and perSecond > 0 and staminaRandom:NextNumber() < perSecond * dt then
		flickerUntil = now + staminaRandom:NextNumber(flick.MinSeconds, flick.MaxSeconds)
	end
	local flickering = now < flickerUntil

	-- Màu và kích thước
	local color = if exhausted then look.ExhaustedColor else staminaColor(staminaShown)
	local width = if exhausted then math.max(staminaShown, look.ExhaustedMinWidth) else staminaShown
	local fade = 1 - staminaAlpha
	local dim = if flickering then flick.Dim else 0
	local k = staminaK

	staminaBar.Size = UDim2.new(width, 0, 0, look.Height * k * thickness)
	staminaBar.ImageColor3 = color
	staminaBar.ImageTransparency = math.max(fade, dim)

	staminaGlow.Size = UDim2.new(width * look.GlowWidthRatio, 0, 0, look.GlowHeight * k * thickness)
	staminaGlow.ImageColor3 = color
	staminaGlow.ImageTransparency = 1 - (1 - look.GlowTransparency) * (1 - math.max(fade, dim))

end

function Stamina.Build(ctx: Util.Context)
	build(ctx)
end

-- Thanh rộng theo cả màn hình nên không dùng UIScale; chỉ độ dày nhân theo tỉ lệ màn hình
function Stamina.Rescale(fit: number)
	staminaK = math.clamp(fit, LOOK.MinScale, Util.MaxScale)
	staminaRoot.Size = UDim2.new(1, 0, 0, math.ceil(LOOK.AreaHeight * staminaK))
	staminaRoot.Position = UDim2.new(0.5, 0, 1, -LOOK.BottomGap * staminaK)
end

function Stamina.Render(dt: number, now: number)
	render(dt, now)
end

return Stamina
