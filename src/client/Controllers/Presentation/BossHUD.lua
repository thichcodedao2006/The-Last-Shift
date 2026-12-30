--!strict
-- Controllers/Presentation/BossHUD (Nam) · HUD trận boss Shade
-- Đọc Attribute của ReplicatedStorage.BossState (BossService ghi) và BossIn, BossCarry trên người chơi.
-- Bố cục (thống nhất với HUD có sẵn, không đè nhau):
--   - Giữa trên, ngay dưới đồng hồ đêm (HUD/Clock): đồng hồ trận, rồi các dòng báo (cắt đèn, mở cổng) xếp chồng,
--     dòng nào trống thì dòng dưới dồn lên. Đang nằm bò thì cả khối tụt xuống dưới đồng hồ nằm bò và lời nhắc
--     (HUD/Clock.DownedHint).
--   - Ngay trên thanh túi đồ (HUD/Hotbar): số bộ cả nhóm và lượt, việc của mình. Ẩn tạm khi vòng giữ E
--     (InteractionPrompt, 75% chiều cao màn hình) đang hiện, để không đè chữ của vòng giữ E trên màn hình thấp.
--   - Giữa màn hình: bảng cách chơi (đầu lượt 1, BossState.GuideUntil), hết giờ / đánh lại, kết quả.
--   - Viền gói quân trang trong tầm OUTLINE_RANGE (khi mình còn mang được thêm).
--   - Thanh tiến độ vùng sáng nổi trên mỗi cầu dao (tag BossSwitch, Attribute BossCharge), vạch ở ZoneLitAt.
--   - Viền sáng quanh hộp cầu dao (Tiến 30/12, thay bóng đèn treo): chưa vặn thì viền mảnh, đang sáng thì vàng đậm, sắp
--     bị cắt thì chớp, đang bị cắt thì đỏ. Khuất sau vật khác thì không thấy.
--   - Đã qua cổng (Player.BossOut): báo đã thoát và đang chờ mấy người.
--   - Hết sanity (Player.State = "Dead"): báo đã chết, đồng đội đánh tiếp.
--   - Trong trận tắt phím R/J (sổ nhiệm vụ) và M/Tab (sơ đồ), ẩn 2 nút R, M bên phải màn hình.
-- Chữ cùng kiểu HUD/Clock, HUD/Sanity: Special Elite, màu giấy cũ, viền mờ, bóng đổ lệch (2, 3).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)

local player = Players.LocalPlayer

local RESULT_SECONDS = 6
local PHASE_NOTICE_SECONDS = 4 -- Shade lên nấc / cổng mở: báo bấy nhiêu giây
local OUTLINE_RANGE = 15 -- stud (spec Sang: gói trong tầm 15 stud có viền phản quang mờ)
local FONT = Font.new("rbxasset://fonts/families/SpecialElite.json")
local INK = Color3.fromRGB(232, 223, 200) -- như HUD/Clock
local DIM = Color3.fromRGB(176, 168, 150)
local RED = Color3.fromRGB(230, 86, 74)
local LAMP = Color3.fromRGB(240, 196, 92)
local OLIVE = Color3.fromRGB(184, 200, 132)
local OUTLINE = Color3.fromRGB(214, 226, 170)
local TOP_Y = 54 -- dưới đồng hồ đêm (HUD/Clock: y 7, cao 42)
local TOP_Y_DOWNED = 136 -- dưới lời nhắc nằm bò (HUD/Clock.DownedHint: y 98, cao 31)
local BOTTOM_Y = -122 -- mép dưới khối dưới: ngay trên thanh túi đồ (HUD/Hotbar: cách đáy 42, cao 76), px thiết kế
-- Co giãn theo màn hình giống HUD/init.updateScale (21/12): trước đây số px cố định nên màn to (game thật toàn màn
-- hình) thanh túi đồ phóng to đè lên chữ "Uniforms · Lights · Attempt", còn khung Studio nhỏ thì không thấy lỗi.
local DESIGN_SIZE = Vector2.new(1920, 1080) -- HUD/Util.DesignSize
local GUIDE_MIN_SCALE = 0.7 -- bảng cách chơi: màn nhỏ (điện thoại) vẫn phải đọc được
local MIN_SCALE, MAX_SCALE = 0.5, 1.4 -- HUD/Hotbar LOOK.MinScale, HUD/Util.MaxScale
local HOTBAR_SCALE = 1.5 -- HUD/Hotbar LOOK.Scale: thanh túi đồ phóng thêm bấy nhiêu lần

local BAR_RANGE = 60 -- stud: thanh vùng sáng trên cầu dao hiện trong tầm này
-- Viền hộp cầu dao theo trạng thái vùng: độ trong của viền và của phần tô
local SWITCH_LOOK = {
	Idle = { Color = LAMP, Outline = 0.35, Fill = 0.9 },
	Lit = { Color = Color3.fromRGB(255, 214, 110), Outline = 0, Fill = 0.45 },
	Cut = { Color = RED, Outline = 0.1, Fill = 0.6 },
}
local WARN_BLINKS = 3 -- lần chớp mỗi giây khi vùng sắp bị cắt

local LOCKED_ACTIONS = { "TaskList", "Map" } -- InputAction trong PlayerGui.PlayerActions (Player/Input)

local BossHUD = {}

type Line = { text: TextLabel, shadow: TextLabel }

-- Một dòng chữ căn giữa trong `parent`, kèm bóng đổ
local function line(parent: Instance, name: string, height: number, textSize: number): Line
	local function make(n: string, offset: Vector2, color: Color3, transparency: number, z: number): TextLabel
		local l = Instance.new("TextLabel")
		l.Name = n
		l.BackgroundTransparency = 1
		l.FontFace = FONT
		l.TextSize = textSize
		l.TextColor3 = color
		l.TextTransparency = transparency
		l.TextStrokeTransparency = if transparency > 0 then 1 else 0.35
		l.AnchorPoint = Vector2.new(0.5, 0)
		l.Size = UDim2.new(1, 0, 0, height)
		l.Position = UDim2.new(0.5, offset.X, 0, offset.Y)
		l.ZIndex = z
		l.Text = ""
		l.Parent = parent
		return l
	end
	return {
		shadow = make(name .. "Shadow", Vector2.new(2, 3), Color3.new(0, 0, 0), 0.45, 1),
		text = make(name, Vector2.zero, INK, 0, 2),
	}
end

local function set(l: Line, text: string, color: Color3?)
	l.text.Text = text
	l.shadow.Text = text
	if color then
		l.text.TextColor3 = color
	end
end

local function moveTo(l: Line, y: number)
	l.text.Position = UDim2.new(0.5, 0, 0, y)
	l.shadow.Position = UDim2.new(0.5, 2, 0, y + 3)
end

local function fmt(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	return string.format("%02d:%02d", s // 60, s % 60)
end

local function lights(ids: string): number
	local n = 0
	for _ in string.gmatch(ids, "[^,%s]+") do
		n += 1
	end
	return n
end

-- PlayerGui có cả InputContext "Notebook" (Player/Input) lẫn ScreenGui "Notebook": tìm đúng ScreenGui
local function screenGui(playerGui: Instance, name: string): ScreenGui?
	for _, child in playerGui:GetChildren() do
		if child.Name == name and child:IsA("ScreenGui") then
			return child
		end
	end
	return nil
end

-- Phím R/M và 2 nút bên phải: tắt trong trận, trả lại khi xong
local locked = false
local function setLocked(on: boolean)
	if on == locked then
		return
	end
	locked = on
	local playerGui = player:FindFirstChild("PlayerGui")
	if playerGui == nil then
		return
	end
	local context = playerGui:FindFirstChild("PlayerActions")
	for _, name in LOCKED_ACTIONS do
		local action = context and context:FindFirstChild(name)
		if action and action:IsA("InputAction") then
			action.Enabled = not on
		end
	end
	local notebook = screenGui(playerGui, "Notebook")
	local rButton = notebook and notebook:FindFirstChild("JButton")
	if rButton and rButton:IsA("GuiObject") then
		rButton.Visible = not on
	end
	local minimap = screenGui(playerGui, "Minimap")
	local mButton = minimap and minimap:FindFirstChild("MButton")
	if mButton and mButton:IsA("GuiObject") then
		mButton.Visible = not on
	end
end

-- Viền gói quân trang gần người chơi
local outlines: { [BasePart]: Highlight } = {}
local function updateOutlines(show: boolean)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local arena = workspace:FindFirstChild("KhuBoss")
	local folder = arena and arena:FindFirstChild("GoiQuanTrang")
	local near: { [BasePart]: boolean } = {}
	if show and root and folder then
		for _, pack in folder:GetChildren() do
			if pack:IsA("BasePart") and (pack.Position - root.Position).Magnitude <= OUTLINE_RANGE then
				near[pack] = true
			end
		end
	end
	for pack, highlight in outlines do
		if not near[pack] or pack.Parent == nil then
			highlight:Destroy()
			outlines[pack] = nil
		end
	end
	for pack in near do
		if outlines[pack] == nil then
			local highlight = Instance.new("Highlight")
			highlight.Name = "BossOutline"
			highlight.Adornee = pack
			highlight.DepthMode = Enum.HighlightDepthMode.Occluded -- không nhìn xuyên tường
			highlight.FillTransparency = 1
			highlight.OutlineColor = OUTLINE
			highlight.OutlineTransparency = 0.25
			highlight.Parent = pack
			outlines[pack] = highlight
		end
	end
end

-- Thanh tiến độ vùng sáng trên một cầu dao
local bars: { [BasePart]: BillboardGui } = {}
local function addBar(switch: Instance)
	if not switch:IsA("BasePart") or bars[switch] then
		return
	end
	local board = Instance.new("BillboardGui")
	board.Name = "BossZoneBar"
	board.Adornee = switch
	board.Size = UDim2.fromOffset(90, 10)
	board.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
	board.MaxDistance = BAR_RANGE
	board.AlwaysOnTop = false
	board.Enabled = false
	local back = Instance.new("Frame")
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.new(0, 0, 0)
	back.BackgroundTransparency = 0.4
	back.BorderSizePixel = 0
	back.Parent = board
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = LAMP
	fill.BorderSizePixel = 0
	fill.Parent = back
	local mark = Instance.new("Frame")
	mark.Size = UDim2.new(0, 2, 1, 4)
	mark.AnchorPoint = Vector2.new(0.5, 0.5)
	mark.Position = UDim2.fromScale(Config.Boss.ZoneLitAt, 0.5)
	mark.BackgroundColor3 = INK
	mark.BorderSizePixel = 0
	mark.Parent = back
	local function refresh()
		local charge = switch:GetAttribute("BossCharge")
		local value = if typeof(charge) == "number" then charge else 0
		fill.Size = UDim2.fromScale(math.clamp(value, 0, 1), 1)
		fill.BackgroundColor3 = if value >= Config.Boss.ZoneLitAt then LAMP else DIM
	end
	refresh()
	switch:GetAttributeChangedSignal("BossCharge"):Connect(refresh)
	board.Parent = player:WaitForChild("PlayerGui")
	bars[switch] = board
	switch.Destroying:Connect(function()
		board:Destroy()
		bars[switch] = nil
	end)
end

-- Viền hộp cầu dao: thanh `bars` có cho cầu dao nào thì cầu dao đó có viền, chỉ hiện khi mình đứng trong SwitchGlowRange
local glows: { [BasePart]: Highlight } = {}
local function hasId(ids: any, id: any): boolean
	if type(ids) ~= "string" then
		return false
	end
	for found in string.gmatch(ids, "[^,%s]+") do
		if found == tostring(id) then
			return true
		end
	end
	return false
end

local function updateGlows(show: boolean, state: Instance)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local here = if root and root:IsA("BasePart") then root.Position else nil
	for switch, glow in glows do
		if switch.Parent == nil then
			glow:Destroy()
			glows[switch] = nil
		else
			glow.Enabled = show and here ~= nil and (switch.Position - here).Magnitude <= Config.Boss.SwitchGlowRange
		end
	end
	if not show then
		return
	end
	local cutOff, cutWarn = state:GetAttribute("CutOff"), state:GetAttribute("CutWarn")
	for switch in bars do
		local glow = glows[switch]
		if glow == nil then
			glow = Instance.new("Highlight")
			glow.Name = "BossSwitchGlow"
			glow.Adornee = switch
			glow.DepthMode = Enum.HighlightDepthMode.Occluded
			glow.Enabled = false -- khung hình sau mới xét khoảng cách
			glow.Parent = switch
			glows[switch] = glow
		end
		local id = switch:GetAttribute("BossSwitch")
		local charge = switch:GetAttribute("BossCharge")
		local lit = typeof(charge) == "number" and charge >= Config.Boss.ZoneLitAt
		local look = if hasId(cutOff, id) then SWITCH_LOOK.Cut elseif lit then SWITCH_LOOK.Lit else SWITCH_LOOK.Idle
		if hasId(cutWarn, id) and math.floor(os.clock() * WARN_BLINKS * 2) % 2 == 0 then
			look = SWITCH_LOOK.Cut
		end
		glow.OutlineColor = look.Color
		glow.FillColor = look.Color
		glow.OutlineTransparency = look.Outline
		glow.FillTransparency = look.Fill
	end
end

function BossHUD.Start()
	for _, switch in CollectionService:GetTagged("BossSwitch") do
		addBar(switch)
	end
	CollectionService:GetInstanceAddedSignal("BossSwitch"):Connect(addBar)

	local state = ReplicatedStorage:WaitForChild("BossState")
	local playerGui = player:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "BossHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 1 -- dưới sổ nhiệm vụ, sơ đồ, mini game
	gui.Enabled = false
	gui.Parent = playerGui

	local function group(name: string, height: number, anchorY: number): Frame
		local f = Instance.new("Frame")
		f.Name = name
		f.BackgroundTransparency = 1
		f.AnchorPoint = Vector2.new(0.5, anchorY)
		f.Size = UDim2.fromOffset(640, height)
		f.Parent = gui
		return f
	end

	-- Giữa trên: đồng hồ trận + các dòng báo
	local top = group("Top", 136, 0)
	local clock = line(top, "Clock", 38, 36)
	moveTo(clock, 0)
	local notices = { line(top, "Notice1", 22, 19), line(top, "Notice2", 22, 19), line(top, "Notice3", 22, 19) }

	-- Trên thanh túi đồ: số bộ, lượt, việc của mình
	local bottom = group("Bottom", 46, 1)
	bottom.Position = UDim2.new(0.5, 0, 1, BOTTOM_Y)
	local count = line(bottom, "Count", 22, 20)
	moveTo(count, 0)
	local mine = line(bottom, "Mine", 20, 16)
	moveTo(mine, 24)

	-- Giữa màn hình
	local middle = group("Middle", 48, 0.5)
	middle.Position = UDim2.fromScale(0.5, 0.42)
	middle.Size = UDim2.new(0.8, 0, 0, 48)
	local banner = line(middle, "Banner", 48, 40)
	moveTo(banner, 0)

	-- Bảng cách chơi: chỉ hiện trong GuideSeconds đầu lượt 1
	local guide = Instance.new("Frame")
	guide.Name = "Guide"
	guide.AnchorPoint = Vector2.new(0.5, 1)
	guide.Position = UDim2.fromScale(0.5, 0.6) -- mép dưới nằm trên phụ đề (Presentation/Story: 0,685)
	guide.Size = UDim2.fromOffset(760, 240)
	guide.BackgroundColor3 = Color3.new(0, 0, 0)
	guide.BackgroundTransparency = 0.3
	guide.BorderSizePixel = 0
	guide.Visible = false
	guide.Parent = gui
	local guideCorner = Instance.new("UICorner")
	guideCorner.CornerRadius = UDim.new(0, 6)
	guideCorner.Parent = guide
	local guideScale = Instance.new("UIScale")
	guideScale.Parent = guide
	local guideLines: { Line } = {}
	for i, y in { 12, 54, 86, 118, 158, 202 } do
		local l = line(guide, `Guide{i}`, 30, if i == 1 then 30 else 21)
		moveTo(l, y)
		table.insert(guideLines, l)
	end
	local function showGuide(seconds: number, need: number, zonesNeed: number)
		local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		local hold = if touch then "Hold the button" else "Hold E"
		set(guideLines[1], "HOW TO SURVIVE", INK)
		set(guideLines[2], `1. Collect {need} uniforms as a team. {hold} to take one.`, INK)
		set(guideLines[3], `2. {hold} at the breakers. Keep {zonesNeed} lights on at once.`, INK)
		set(guideLines[4], "3. The gates open. Get out through either one. It can't follow you.", INK)
		set(guideLines[5], "If a shelf shakes, look away. At 0 sanity you're dead.", RED)
		set(guideLines[6], `The clock starts in {math.ceil(seconds)}s`, LAMP)
	end

	-- Co giãn: chữ theo tỉ lệ màn hình, khối dưới bám mép trên thanh túi đồ (đã phóng HOTBAR_SCALE)
	local fit = 1
	for _, g in { top, bottom, middle } do
		local s = Instance.new("UIScale")
		s.Name = "FitScale"
		s.Parent = g
	end
	local function rescale()
		local camera = workspace.CurrentCamera
		if camera == nil then
			return
		end
		local view = camera.ViewportSize
		fit = math.clamp(math.min(view.X / DESIGN_SIZE.X, view.Y / DESIGN_SIZE.Y), MIN_SCALE, MAX_SCALE)
		for _, g in { top, bottom, middle } do
			(g:FindFirstChild("FitScale") :: UIScale).Scale = fit
		end
		guideScale.Scale = math.max(fit, GUIDE_MIN_SCALE)
		bottom.Position = UDim2.new(0.5, 0, 1, BOTTOM_Y * fit * HOTBAR_SCALE)
	end
	rescale()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
	end

	-- Lời nhắc nằm bò của HUD/Clock, vòng giữ E: các controller khác có thể dựng sau controller này, tìm lại tới khi thấy
	local downedHint: GuiObject? = nil
	local interactPrompt: GuiObject? = nil
	local function refreshRefs()
		if downedHint == nil or downedHint.Parent == nil then
			local hud = screenGui(playerGui, "HUD")
			local hudClock = hud and hud:FindFirstChild("Clock")
			local hint = hudClock and hudClock:FindFirstChild("DownedHint")
			downedHint = if hint and hint:IsA("GuiObject") then hint else nil
		end
		if interactPrompt == nil or interactPrompt.Parent == nil then
			local promptGui = screenGui(playerGui, "InteractionPrompt")
			local frame = promptGui and promptGui:FindFirstChild("Frame") -- khung vòng giữ E (Player/Interaction)
			interactPrompt = if frame and frame:IsA("GuiObject") then frame else nil
		end
	end

	local endedAt = 0
	state:GetAttributeChangedSignal("Phase"):Connect(function()
		if state:GetAttribute("Phase") == "Ended" then
			endedAt = os.clock()
		end
	end)

	RunService.RenderStepped:Connect(function()
		local phase = state:GetAttribute("Phase")
		local inFight = player:GetAttribute("BossIn") == true and (phase == "Fight" or phase == "Retry")
		local showResult = phase == "Ended" and endedAt > 0 and os.clock() - endedAt < RESULT_SECONDS
		local maxCarry = state:GetAttribute("MaxCarry") or 3
		local teamDone = (state:GetAttribute("Got") or 0) >= (state:GetAttribute("Need") or 0)
		local carrying = player:GetAttribute("BossCarry") or 0
		local dead = player:GetAttribute("State") == "Dead"
		local out = player:GetAttribute("BossOut") == true or dead -- không còn đánh: đã qua cổng, hoặc đã chết
		setLocked(inFight)
		for _, board in bars do
			board.Enabled = inFight and not out
		end
		updateGlows(inFight and phase == "Fight" and not out, state)
		updateOutlines(inFight and phase == "Fight" and not out and carrying < maxCarry and not teamDone)
		gui.Enabled = inFight or showResult
		if not gui.Enabled then
			guide.Visible = false
			return
		end
		refreshRefs()
		local downed = downedHint ~= nil and downedHint.Visible
		top.Position = UDim2.new(0.5, 0, 0, (if downed then TOP_Y_DOWNED else TOP_Y) * fit)
		bottom.Visible = not (interactPrompt ~= nil and interactPrompt.Visible)

		if phase == "Ended" then
			local won = state:GetAttribute("Result") == "Won"
			top.Visible = false
			bottom.Visible = false
			guide.Visible = false
			set(banner, if won then "Squad 9, dismissed." else "The Shade has won.", if won then OLIVE else RED)
			return
		end
		top.Visible = true

		local now = workspace:GetServerTimeNow()
		local got = state:GetAttribute("Got") or 0
		local need = state:GetAttribute("Need") or 0
		local attempt = state:GetAttribute("Attempt") or 1
		local maxAttempts = state:GetAttribute("MaxAttempts") or 1
		local escape = state:GetAttribute("EscapeOpen") == true

		local remaining = (state:GetAttribute("EndsAt") or now) - now
		local guideLeft = (state:GetAttribute("GuideUntil") or 0) - now
		guide.Visible = phase == "Fight" and guideLeft > 0
		if guide.Visible then
			showGuide(guideLeft, need, state:GetAttribute("ZonesNeed") or 0)
			remaining = math.min(remaining, Config.Boss.FightSeconds) -- đồng hồ đứng yên tới khi bảng tắt
		end
		set(clock, fmt(remaining), if remaining <= 30 then RED else INK)

		-- Dòng báo dưới đồng hồ: cắt đèn, mở cổng; dòng trống thì dòng sau dồn lên
		local messages: { { text: string, color: Color3 } } = {}
		local phaseAt = state:GetAttribute("ShadePhaseAt") or 0
		local outCount = state:GetAttribute("Out") or 0
		local total = state:GetAttribute("Players") or 1
		if dead then
			table.insert(messages, { text = "It took your mind. Your team fights on.", color = RED })
		elseif out then
			table.insert(messages, { text = "You made it out. It can't reach you here.", color = OLIVE })
		elseif phaseAt > 0 and now - phaseAt < PHASE_NOTICE_SECONDS then
			local text = if escape then "It no longer fears the light." else "The closer you get, the harder it hunts."
			table.insert(messages, { text = text, color = RED })
		end
		local warnCount = lights(state:GetAttribute("CutWarn") or "")
		local offCount = lights(state:GetAttribute("CutOff") or "")
		if offCount > 0 and not out then
			local back = math.ceil((state:GetAttribute("CutOffUntil") or now) - now)
			local what = if offCount == 1 then "A light is out" else `{offCount} lights are out`
			table.insert(messages, { text = `{what}, back on in {back}s`, color = RED })
		elseif warnCount > 0 and not out then
			local at = math.ceil((state:GetAttribute("CutWarnAt") or now) - now)
			local what = if warnCount == 1 then "A light goes out" else `{warnCount} lights go out`
			table.insert(messages, { text = `{what} in {at}s`, color = LAMP })
		end
		if escape and not out then
			table.insert(messages, { text = "The gates are open. You're safe once you're through.", color = OLIVE })
		end
		for i, l in notices do
			local m = messages[i]
			set(l, if m then m.text else "", if m then m.color else nil)
			moveTo(l, 40 + (i - 1) * 24)
		end

		-- Trên thanh túi đồ
		local zonesLit = state:GetAttribute("ZonesLit") or 0
		local zonesNeed = state:GetAttribute("ZonesNeed") or 0
		set(
			count,
			`Uniforms {got}/{need}  ·  Lights {zonesLit}/{zonesNeed}`
				.. (if maxAttempts > 1 then `  ·  Attempt {attempt}/{maxAttempts}` else "")
		)
		if dead then
			set(mine, "", nil)
		elseif out then
			set(mine, `Waiting for the others. {outCount}/{total} are out.`, OLIVE)
		elseif escape then
			local others = if outCount > 0 then ` {outCount}/{total} are out.` else ""
			set(mine, "Run for either gate." .. others, OLIVE)
		elseif got >= need and zonesLit < zonesNeed then
			set(mine, `Now the breakers: hold until {zonesNeed} lights are on at once.`, LAMP)
		elseif carrying >= maxCarry then
			set(mine, `You carry {carrying}/{maxCarry}. Help the others.`, OLIVE)
		else
			set(mine, `Find {need - got} more in the dark. You carry {carrying}/{maxCarry}.`, DIM)
		end

		if phase == "Retry" then
			local retryIn = math.max(0, math.ceil((state:GetAttribute("RetryAt") or now) - now))
			set(banner, `Time's up. Try again in {retryIn}s`, RED)
		else
			set(banner, "")
		end
	end)
end

return BossHUD