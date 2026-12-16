--!strict
-- Controllers/Monsters/HideCheck (cụm K5, client) · canh vạch khi núp tủ (Thành 15/12)
-- Server (Services/Monsters/HideCheckService) giao lượt qua Attribute của người chơi: HideCheckId (mã lượt),
-- HideCheckLevel (1, 2, 3), HideCheckEnd (giờ server hết hạn). Hiện thanh ngang giữa màn hình: vạch xám chạy qua
-- lại, một vùng xanh. Bấm chuột / chạm / Space khi vạch trong xanh: qua ("Done"). Bấm trượt hoặc hết giờ: "Fail",
-- server đẩy ra khỏi tủ. Độ khó (bề rộng xanh, tốc độ vạch) theo Config.Hiding.Check.
-- Hình dáng theo bản chơi thử "Canh vạch" (02/12) và panel Bẻ khoá MG8. Bản chơi thử: lệnh chat /canhvach.
-- Bấm vào tủ đang khoá (trượt bị đẩy ra, khoá Config.Hiding.Check.LockSeconds giây): server gửi Fx "HideLocked",
-- hiện chữ "Tủ bị khóa" giữa màn hình.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local player = Players.LocalPlayer

local HideCheck = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PanelImage = "rbxassetid://112437435928662", -- mg_panel_lg dùng chung với các mini game khác, 9-slice
	PanelSlice = Rect.new(24, 24, 1096, 576),
	Size = Vector2.new(560, 150),
	ScreenPoint = Vector2.new(0.5, 0.5),
	Offset = Vector2.new(0, 140), -- thấp hơn giữa màn hình một chút: vẫn nhìn được qua khe tủ
	DesignSize = Vector2.new(1920, 1080),
	Scale = 1.3,
	MinScale = 0.5,
	MaxScale = 1.4,
	TrackY = 52,
	TrackHeight = 40,
	TrackInset = 18,
	MarkerWidth = 14,
	BarColor = Color3.fromRGB(28, 27, 25),
	RimColor = Color3.fromRGB(10, 10, 9),
	GreenColor = Color3.fromRGB(169, 217, 107),
	GreenEdge = Color3.fromRGB(63, 207, 90),
	MarkerColor = Color3.fromRGB(176, 180, 186),
	MarkerEdge = Color3.fromRGB(235, 231, 223),
	HitColor = Color3.fromRGB(214, 245, 192),
	MissColor = Color3.fromRGB(255, 74, 58),
	TextColor = Color3.fromRGB(241, 241, 238),
	OkColor = Color3.fromRGB(157, 255, 180),
	AlertColor = Color3.fromRGB(255, 138, 122),
	DimColor = Color3.fromRGB(79, 74, 69),
	Muted = 0.4,
	Font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	TextSize = 14,
	ResultSeconds = 0.45, -- giữ panel bấy nhiêu giây sau khi bấm cho thấy kết quả
	IgnoreFirstSeconds = 0.15, -- bỏ cú bấm ngay lúc panel vừa hiện (lỡ tay)
	LockedText = "Locker jammed",
	LockedSeconds = 1.5, -- chữ "Tủ bị khóa" hiện bấy nhiêu giây rồi mờ dần
	LockedOffset = Vector2.new(0, 60), -- dưới tâm màn hình (px khung thiết kế)
	LockedTextSize = 22,
	MinJump = 0.25, -- vùng xanh cách vạch lúc đầu ít nhất bấy nhiêu chiều dài thanh
}

local gui: ScreenGui
local root: Frame
local scale: UIScale
local body: Frame
local timer: TextLabel
local hint: TextLabel
local track: Frame
local green: Frame
local marker: Frame
local markerStroke: UIStroke
local lockedLabel: TextLabel
local lockedUntil = 0
local catcher: TextButton

-- Trạng thái
local open = false
local demo = false
local currentId = 0
local level = 1
local endAt = 0 -- giờ server (lượt thật) hoặc os.clock() (chơi thử)
local openedAt = 0
local pos = 0.5
local dir = 1
local greenFrom = 0.3
local greenWidth = 0.22
local speed = 1
local resultUntil = 0 -- > 0: đã bấm, chờ đóng
local rng = Random.new()

local function now(): number
	return if demo then os.clock() else workspace:GetServerTimeNow()
end

local function frame(name: string, parent: Instance, size: UDim2, position: UDim2): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Size = size
	f.Position = position
	f.Parent = parent
	return f
end

local function corner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

local function stroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
	return s
end

local function label(name: string, parent: Instance, size: number?): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.FontFace = LOOK.Font
	t.TextSize = size or LOOK.TextSize
	t.TextColor3 = LOOK.TextColor
	t.TextStrokeTransparency = 0.6
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.RichText = true
	t.Parent = parent
	return t
end

-- Vạch và vùng xanh không đi vào phần bo tròn hai đầu thanh
local function inset(): number
	return (LOOK.TrackHeight / 2) / (LOOK.Size.X - 2 * LOOK.TrackInset)
end

local function rulesAt(n: number): (number, number)
	local c = Config.Hiding.Check
	local i = math.clamp(n, 1, #c.GreenPct)
	return c.GreenPct[i] / 100, c.Speed[math.min(i, #c.Speed)]
end

local function placeGreen()
	local edge = inset()
	local lo, hi = edge, math.max(edge, 1 - edge - greenWidth)
	local from = rng:NextNumber(lo, hi)
	for _ = 1, 12 do
		if math.abs(from + greenWidth / 2 - pos) >= LOOK.MinJump then
			break
		end
		from = rng:NextNumber(lo, hi)
	end
	greenFrom = from
	green.Position = UDim2.fromScale(greenFrom, 0)
	green.Size = UDim2.fromScale(greenWidth, 1)
end

local function renderMarker()
	marker.Position = UDim2.new(pos, 0, 0.5, 0)
end

local function close()
	open = false
	resultUntil = 0
	root.Visible = false
	catcher.Visible = false
	catcher.Modal = false
end

local function openRound(isDemo: boolean, id: number, n: number, deadline: number)
	demo = isDemo
	currentId = id
	level = n
	endAt = deadline
	openedAt = os.clock()
	resultUntil = 0
	greenWidth, speed = rulesAt(n)
	local edge = inset()
	pos = rng:NextNumber(edge, 1 - edge)
	dir = if rng:NextNumber() < 0.5 then 1 else -1
	placeGreen()
	renderMarker()
	marker.BackgroundColor3 = LOOK.MarkerColor
	markerStroke.Color = LOOK.MarkerEdge
	hint.Text = "Press when the bar is in the green zone"
	open = true
	root.Visible = true
	catcher.Visible = true
	catcher.Modal = true -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra
	scale.Scale = scale.Scale * 0.96
end

local function report(result: string)
	if not demo then
		Net.Fire("HideCheck", currentId, result)
	end
end

local function pick()
	if not open or resultUntil > 0 or os.clock() - openedAt < LOOK.IgnoreFirstSeconds then
		return
	end
	local hit = pos >= greenFrom and pos <= greenFrom + greenWidth
	resultUntil = os.clock() + LOOK.ResultSeconds
	if hit then
		marker.BackgroundColor3 = LOOK.HitColor
		markerStroke.Color = LOOK.GreenEdge
		report("Done")
	else
		marker.BackgroundColor3 = LOOK.MissColor
		markerStroke.Color = LOOK.MissColor
		report("Fail")
	end
end

local function updateScale()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local view = camera.ViewportSize
	local fit = math.min(view.X / LOOK.DesignSize.X, view.Y / LOOK.DesignSize.Y)
	local k = math.clamp(fit, LOOK.MinScale, LOOK.MaxScale) * LOOK.Scale
	scale.Scale = k
	root.Position = UDim2.new(LOOK.ScreenPoint.X, LOOK.Offset.X * k, LOOK.ScreenPoint.Y, LOOK.Offset.Y * k)
	local textScale = math.clamp(fit, LOOK.MinScale, LOOK.MaxScale)
	local lockedScale = lockedLabel:FindFirstChildOfClass("UIScale")
	if lockedScale then
		lockedScale.Scale = textScale
	end
	lockedLabel.Position = UDim2.new(0.5, LOOK.LockedOffset.X * textScale, 0.5, LOOK.LockedOffset.Y * textScale)
end

local function render(dt: number)
	local t = os.clock()
	if lockedLabel.TextTransparency < 1 or t < lockedUntil then
		lockedLabel.TextTransparency = if t < lockedUntil then 0 else math.min(1, lockedLabel.TextTransparency + dt * 4)
		lockedLabel.TextStrokeTransparency = 0.5 + 0.5 * lockedLabel.TextTransparency
	end
	if not open then
		return
	end
	local camera = workspace.CurrentCamera
	if camera then
		local view = camera.ViewportSize
		local fit = math.min(view.X / LOOK.DesignSize.X, view.Y / LOOK.DesignSize.Y)
		local target = math.clamp(fit, LOOK.MinScale, LOOK.MaxScale) * LOOK.Scale
		scale.Scale += (target - scale.Scale) * math.min(1, dt * 14) -- nảy nhẹ lúc hiện
	end
	if resultUntil > 0 then
		if t >= resultUntil then
			close()
		end
		return -- vạch dừng đúng chỗ vừa bấm
	end
	local left = math.max(0, endAt - now())
	timer.Text = string.format("0:%02d", math.ceil(left))
	timer.TextColor3 = if left <= 1.5 then LOOK.AlertColor else LOOK.TextColor
	if left <= 0 then
		resultUntil = t + LOOK.ResultSeconds
		hint.Text = '<font color="#FF8A7A">Time is up</font>'
		report("Fail")
		return
	end
	local edge = inset()
	pos += dir * speed * dt
	if pos > 1 - edge then
		pos = 2 * (1 - edge) - pos
		dir = -1
	elseif pos < edge then
		pos = 2 * edge - pos
		dir = 1
	end
	renderMarker()
end

local function build()
	local look = LOOK
	gui = Instance.new("ScreenGui")
	gui.Name = "HideCheck"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 6 -- trên HUD và MinigameUI
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	catcher = Instance.new("TextButton")
	catcher.Name = "HideCheckTap"
	catcher.Text = ""
	catcher.AutoButtonColor = false
	catcher.BackgroundTransparency = 1
	catcher.Size = UDim2.fromScale(1, 1)
	catcher.Visible = false
	catcher.ZIndex = 1
	catcher.Parent = gui
	catcher.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			pick()
		end
	end)

	root = frame("Panel", gui, UDim2.fromOffset(look.Size.X, look.Size.Y), UDim2.fromScale(0.5, 0.5))
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Visible = false
	root.ZIndex = 2
	scale = Instance.new("UIScale")
	scale.Parent = root

	body = frame("Body", root, UDim2.fromScale(1, 1), UDim2.new())
	local panel = Instance.new("ImageLabel")
	panel.Name = "Image"
	panel.Image = look.PanelImage
	panel.BackgroundTransparency = 1
	panel.ScaleType = Enum.ScaleType.Slice
	panel.SliceCenter = look.PanelSlice
	panel.SliceScale = 0.5
	panel.Size = UDim2.fromScale(1, 1)
	panel.Parent = body
	corner(panel, UDim.new(0, 12))

	timer = label("Timer", body, 18)
	timer.TextXAlignment = Enum.TextXAlignment.Right
	timer.AnchorPoint = Vector2.new(1, 0)
	timer.Position = UDim2.fromOffset(look.Size.X - 16, 9)
	timer.Size = UDim2.fromOffset(60, 22)

	track = frame("Track", body, UDim2.fromOffset(look.Size.X - 2 * look.TrackInset, look.TrackHeight),
		UDim2.fromOffset(look.TrackInset, look.TrackY))
	local bar = frame("Bar", track, UDim2.fromScale(1, 1), UDim2.new())
	bar.BackgroundTransparency = 0
	bar.BackgroundColor3 = look.BarColor
	bar.ClipsDescendants = true
	corner(bar, UDim.new(0.5, 0))
	stroke(bar, look.RimColor, 3)
	green = frame("Green", bar, UDim2.fromScale(0.2, 1), UDim2.new())
	green.BackgroundTransparency = 0
	green.BackgroundColor3 = look.GreenColor
	stroke(green, look.GreenEdge, 3)
	marker = frame("Marker", track, UDim2.new(0, look.MarkerWidth, 1, 16), UDim2.fromScale(0.5, 0.5))
	marker.AnchorPoint = Vector2.new(0.5, 0.5)
	marker.BackgroundTransparency = 0
	marker.BackgroundColor3 = look.MarkerColor
	marker.ZIndex = 3
	corner(marker, UDim.new(0, 3))
	markerStroke = stroke(marker, look.MarkerEdge, 2)

	local fy = look.TrackY + look.TrackHeight + 18
	hint = label("Hint", body)
	hint.Position = UDim2.fromOffset(18, fy)
	hint.Size = UDim2.fromOffset(look.Size.X - 36, 22)

	lockedLabel = label("Locked", gui, look.LockedTextSize)
	lockedLabel.Text = look.LockedText
	lockedLabel.TextColor3 = look.AlertColor
	lockedLabel.TextXAlignment = Enum.TextXAlignment.Center
	lockedLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	lockedLabel.Size = UDim2.fromOffset(400, 32)
	lockedLabel.Position = UDim2.new(0.5, look.LockedOffset.X, 0.5, look.LockedOffset.Y)
	lockedLabel.TextTransparency = 1
	lockedLabel.TextStrokeTransparency = 1
	local lockedScale = Instance.new("UIScale")
	lockedScale.Parent = lockedLabel
end

-- Server giao / thu lượt qua Attribute
local function onAttribute()
	local id = player:GetAttribute("HideCheckId")
	if typeof(id) == "number" then
		if open and not demo and currentId == id then
			return
		end
		local n = player:GetAttribute("HideCheckLevel")
		local deadline = player:GetAttribute("HideCheckEnd")
		openRound(false, id, if typeof(n) == "number" then n else 1,
			if typeof(deadline) == "number" then deadline else workspace:GetServerTimeNow() + Config.Hiding.Check.RoundSeconds)
	elseif open and not demo and resultUntil == 0 then
		close() -- ra khỏi tủ giữa chừng
	end
end

function HideCheck.Start()
	build()
	gui.Parent = player:WaitForChild("PlayerGui")
	updateScale()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end

	player:GetAttributeChangedSignal("HideCheckId"):Connect(onAttribute)
	onAttribute()

	Net.OnClient("Fx", function(kind: any)
		if kind == "HideLocked" then
			lockedUntil = os.clock() + LOOK.LockedSeconds
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not open or processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
			pick()
		end
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		render(dt)
	end)

	-- Bản chơi thử không cần tủ: /canhvach [1|2|3]
	local command = Instance.new("TextChatCommand")
	command.Name = "HideCheckDemoCommand"
	command.PrimaryAlias = "/canhvach"
	command.Triggered:Connect(function(_source: TextSource, text: string)
		local n = tonumber(string.match(text, "%d+")) or 1
		openRound(true, 0, n, os.clock() + Config.Hiding.Check.RoundSeconds)
	end)
	command.Parent = TextChatService
end

return HideCheck
