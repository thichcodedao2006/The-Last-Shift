--!strict
-- Controllers/Presentation/StoryScreen (cụm K7 Trình bày, Tiến 25/12) · hai màn chữ trên nền đen của cốt truyện
--   StoryScreen.Intro(startAt)  năm câu mở đầu trước Đêm 1, hết đúng lúc đồng hồ đêm chạy (startAt, giờ server)
--   StoryScreen.Ending()        thắng boss: chú Tư gọi đủ bảy tên, trang sổ cuối, "SHIFT OVER", rồi lộ màn tổng kết
-- Cả hai chờ tới khi xong mới trả về. Mỗi người tự giữ E (tay cầm X, điện thoại giữ nút trên màn hình) để bỏ qua,
-- không ảnh hưởng người khác. Presentation/Story gọi; câu chữ ở Defs/StoryDefs, số giây ở Config.Story.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local AudioDefs = require(ReplicatedStorage.Shared.Defs.AudioDefs)
local Config = require(ReplicatedStorage.Shared.Config)
local StoryDefs = require(ReplicatedStorage.Shared.Defs.StoryDefs)

local StoryScreen = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	IntroOrder = 900, -- trên mọi HUD, dưới màn loading (1000)
	EndingOrder = 1001, -- che màn tổng kết (LoadingScreen 1000) tới khi kết xong
	DesignSize = Vector2.new(1920, 1080),
	MinScale = 0.5,
	MaxScale = 1.4,
	Font = Font.new("rbxasset://fonts/families/SpecialElite.json"),
	Ink = Color3.fromRGB(232, 223, 200),
	Dim = Color3.fromRGB(150, 145, 132),
	TextSize = 38,
	NameSize = 34,
	NameWidth = 130,
	LastNameWidth = 250,
	NameY = 0.42,
	CardSize = 60,
	SkipSize = 20,
	SkipWidth = 260,
	WaitingTransparency = 0.7, -- tên đã gọi mà chưa đáp
}

type Screen = {
	gui: ScreenGui,
	black: Frame,
	message: TextLabel,
	skipped: boolean,
	close: () -> (),
}

local player = Players.LocalPlayer
local controllers: { [string]: any } = {}

local function fade(target: Instance, seconds: number, props: { [string]: any })
	TweenService:Create(target, TweenInfo.new(seconds), props):Play()
end

-- Mã âm chưa có file thì bỏ qua, không để Audio cảnh báo
local function sound(id: string?): any
	local def = if id then AudioDefs.Sounds[id] else nil
	if id == nil or def == nil or def.Asset == "" or controllers.Audio == nil then
		return nil
	end
	return controllers.Audio.Play2D(id)
end

local function hasFile(id: string): boolean
	local def = AudioDefs.Sounds[id]
	return def ~= nil and def.Asset ~= ""
end

-- Màn kết: chưa có file thì giọng máy đọc (StoryDefs.Voices)
local function endingSpeech(text: string): string
	return (string.gsub(text, "\n", " "))
end

local endingVoice: any = nil -- câu của chú Tư đang đọc, để bỏ qua màn kết thì tắt theo

local function endingSay(id: string?, text: string)
	endingVoice = sound(id)
	if endingVoice == nil and controllers.Audio then
		endingVoice = controllers.Audio.Speak(endingSpeech(text), StoryDefs.Voices[StoryDefs.Ending.SayAs])
	end
end

local function newLabel(parent: Instance, size: number, box: UDim2, y: number): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.FontFace = LOOK.Font
	label.TextSize = size
	label.TextColor3 = LOOK.Ink
	label.TextTransparency = 1
	label.TextWrapped = true
	label.LineHeight = 1.3
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, y)
	label.Size = box
	label.Text = ""
	label.Parent = parent
	return label
end

-- Dòng "Hold E to skip" theo thiết bị đang dùng
local function skipText(): string
	local input = UserInputService.PreferredInput
	if input == Enum.PreferredInput.Touch then
		return StoryDefs.Intro.SkipTouch
	elseif input == Enum.PreferredInput.Gamepad then
		return StoryDefs.Intro.SkipGamepad
	end
	return StoryDefs.Intro.Skip
end

local function newScreen(name: string, order: number, startBlack: boolean): Screen
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = order
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local black = Instance.new("Frame")
	black.Name = "Black"
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BackgroundTransparency = if startBlack then 0 else 1
	black.BorderSizePixel = 0
	black.Parent = gui

	-- Chữ nằm trong khung thiết kế, co giãn theo màn hình như HUD
	local page = Instance.new("Frame")
	page.Name = "Page"
	page.AnchorPoint = Vector2.new(0.5, 0.5)
	page.Position = UDim2.fromScale(0.5, 0.5)
	page.Size = UDim2.fromOffset(LOOK.DesignSize.X, LOOK.DesignSize.Y)
	page.BackgroundTransparency = 1
	page.Parent = black
	local scale = Instance.new("UIScale")
	scale.Parent = page

	local message = newLabel(page, LOOK.TextSize, UDim2.fromOffset(1300, 200), 0.5)
	message.Name = "Message"

	-- Nút bỏ qua, có thanh chạy theo lúc giữ
	local button = Instance.new("TextButton")
	button.Name = "Skip"
	button.AnchorPoint = Vector2.new(0.5, 1)
	button.Position = UDim2.fromScale(0.5, 0.93)
	button.Size = UDim2.fromOffset(LOOK.SkipWidth, 44)
	button.BackgroundTransparency = 1
	button.AutoButtonColor = false
	button.FontFace = LOOK.Font
	button.TextSize = LOOK.SkipSize
	button.TextColor3 = LOOK.Dim
	button.Text = skipText()
	button.Parent = page
	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.fromScale(0.5, 1)
	bar.Size = UDim2.fromOffset(0, 3)
	bar.BackgroundColor3 = LOOK.Ink
	bar.BorderSizePixel = 0
	bar.Parent = button

	-- Phím riêng, ưu tiên cao và Sink: giữ E ở đây không tương tác với vật trước mặt (cùng cách với sổ nhiệm vụ)
	local context = Instance.new("InputContext")
	context.Name = "StorySkip"
	context.Priority = 3000
	context.Sink = true
	local action = Instance.new("InputAction")
	action.Name = "Skip"
	for _, key in { Enum.KeyCode.E, Enum.KeyCode.ButtonX } do
		local binding = Instance.new("InputBinding")
		binding.KeyCode = key
		binding.Parent = action
	end
	local touch = Instance.new("InputBinding")
	touch.UIButton = button
	touch.Parent = action
	action.Parent = context

	local screen: Screen = { gui = gui, black = black, message = message, skipped = false, close = function() end }
	local heldSince: number? = nil
	local connections = {
		action.Pressed:Connect(function()
			heldSince = os.clock()
		end),
		action.Released:Connect(function()
			heldSince = nil
		end),
		UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
			button.Text = skipText()
		end),
		RunService.RenderStepped:Connect(function()
			local camera = workspace.CurrentCamera
			if camera then
				local view = camera.ViewportSize
				local fit = math.min(view.X / LOOK.DesignSize.X, view.Y / LOOK.DesignSize.Y)
				scale.Scale = math.clamp(fit, LOOK.MinScale, LOOK.MaxScale)
			end
			local held = if heldSince then (os.clock() - heldSince) / Config.Story.Intro.SkipHoldSeconds else 0
			bar.Size = UDim2.fromOffset(LOOK.SkipWidth * math.clamp(held, 0, 1), 3)
			if held >= 1 then
				screen.skipped = true
			end
		end),
	}
	screen.close = function()
		for _, connection in connections do
			connection:Disconnect()
		end
		context:Destroy()
		gui:Destroy()
	end
	gui.Parent = player:WaitForChild("PlayerGui")
	context.Parent = player:WaitForChild("PlayerGui")
	return screen
end

-- Chờ, trả về false ngay khi người chơi bỏ qua
local function pause(screen: Screen, seconds: number): boolean
	local untilAt = os.clock() + seconds
	while os.clock() < untilAt do
		if screen.skipped then
			return false
		end
		task.wait()
	end
	return not screen.skipped
end

-- Hiện một đoạn chữ giữa màn hình trong `seconds` giây, tính cả mờ vào và mờ ra
local function say(screen: Screen, text: string, seconds: number, size: number?): boolean
	local fadeSeconds = Config.Story.Intro.FadeSeconds
	screen.message.Text = text
	screen.message.TextSize = size or LOOK.TextSize
	fade(screen.message, fadeSeconds, { TextTransparency = 0 })
	if not pause(screen, math.max(seconds - fadeSeconds, 0)) then
		return false
	end
	fade(screen.message, fadeSeconds, { TextTransparency = 1 })
	return pause(screen, fadeSeconds)
end

-- Mờ cả màn rồi dọn
local function leave(screen: Screen, seconds: number)
	for _, d in screen.black:GetDescendants() do
		if d:IsA("TextLabel") or d:IsA("TextButton") then
			fade(d, seconds / 2, { TextTransparency = 1 })
		elseif d:IsA("Frame") and d.BackgroundTransparency < 1 then
			fade(d, seconds / 2, { BackgroundTransparency = 1 })
		end
	end
	fade(screen.black, seconds, { BackgroundTransparency = 1 })
	task.wait(seconds)
	screen.close()
end

-- Tiếng của một câu mở đầu: At là giây trong câu; có Every thì lặp tới giây To; có Seconds thì tắt sau bấy nhiêu giây
local function playIntroSounds(screen: Screen, list: { StoryDefs.IntroSound }, elapsed: number)
	for _, s in list do
		local at = s.At
		while at <= (s.To or s.At) do
			if at >= elapsed then
				task.delay(at - elapsed, function()
					if screen.skipped or screen.gui.Parent == nil then
						return
					end
					local handle = sound(s.Id)
					if handle and s.Seconds then
						task.delay(s.Seconds, function()
							handle:Stop(0.4)
						end)
					end
				end)
			end
			if s.Every == nil then
				break
			end
			at += s.Every
		end
	end
end

function StoryScreen.Intro(startAt: number)
	local lines = StoryDefs.Intro.Lines
	local screen = newScreen("StoryIntro", LOOK.IntroOrder, true)
	-- Bám giờ server: vào muộn thì xem tiếp từ câu đang tới, không kéo dài quá lúc đồng hồ đêm chạy
	local beginAt = startAt - 1
	for _, line in lines do
		beginAt -= line.Seconds
	end
	for _, line in lines do
		local elapsed = workspace:GetServerTimeNow() - beginAt
		beginAt += line.Seconds
		if elapsed >= line.Seconds then
			continue
		end
		playIntroSounds(screen, line.Sounds, math.max(elapsed, 0))
		local voice = if elapsed < 0.5 then sound(line.Voice) else nil -- vào giữa câu thì chỉ xem chữ
		if not say(screen, line.En, line.Seconds - math.max(elapsed, 0)) then
			if voice then
				voice:Stop(0.3)
			end
			break
		end
	end
	leave(screen, 1)
end

function StoryScreen.Ending()
	local spec = Config.Story.Ending
	local defs = StoryDefs.Ending
	task.wait(spec.DelaySeconds)
	local screen = newScreen("StoryEnding", LOOK.EndingOrder, false)
	fade(screen.black, spec.FadeSeconds, { BackgroundTransparency = 0 })

	-- Bảy tên trên một hàng, hiện dần khi được gọi
	local row = Instance.new("Frame")
	row.Name = "Names"
	row.AnchorPoint = Vector2.new(0.5, 0.5)
	row.Position = UDim2.fromScale(0.5, LOOK.NameY)
	row.Size = UDim2.fromOffset(1400, 60)
	row.BackgroundTransparency = 1
	row.Parent = screen.message.Parent
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row
	local names: { TextLabel } = {}
	for i, name in StoryDefs.Squad do
		local width = if i == #StoryDefs.Squad then LOOK.LastNameWidth else LOOK.NameWidth
		local label = newLabel(row, LOOK.NameSize, UDim2.fromOffset(width, 60), 0.5)
		label.Name = name
		label.LayoutOrder = i
		label.Text = string.upper(name)
		names[i] = label
	end

	local function play(): boolean
		if not pause(screen, spec.FadeSeconds) then
			return false
		end
		for i, label in names do
			local last = i == #names
			endingSay(defs.CallVoice[i], defs.CallSay[i])
			fade(label, 0.3, { TextTransparency = LOOK.WaitingTransparency })
			if not pause(screen, if last then spec.LastCallSeconds else spec.CallSeconds) then
				return false
			end
			if last then
				sound(defs.CrateSound)
			end
			sound(defs.AnswerVoice[i])
			fade(label, 0.3, { TextTransparency = 0 })
			if not pause(screen, if last then spec.LastAnswerSeconds else spec.AnswerSeconds) then
				return false
			end
		end
		screen.message.Position = UDim2.fromScale(0.5, 0.56)
		endingSay(defs.Dismiss.Voice, defs.Dismiss.En)
		if not say(screen, defs.Dismiss.En, spec.DismissSeconds) then
			return false
		end
		for _, label in names do
			fade(label, 0.5, { TextTransparency = 1 })
		end
		screen.message.Position = UDim2.fromScale(0.5, 0.5)
		endingSay(defs.Log.Voice, defs.Log.En)
		return say(screen, defs.Log.En, spec.LogSeconds) and say(screen, defs.Card, spec.CardSeconds, LOOK.CardSize)
	end
	if not play() and endingVoice then
		endingVoice:Stop(0.3)
	end
	leave(screen, spec.FadeSeconds)
end

-- Tạo sẵn giọng màn kết trong lúc đánh boss, rải ra vì Roblox giới hạn số câu mỗi phút
function StoryScreen.PrepareEnding()
	local defs = StoryDefs.Ending
	local texts: { string } = {}
	for i, name in defs.CallSay do
		if not hasFile(defs.CallVoice[i]) then
			table.insert(texts, name)
		end
	end
	if not hasFile(defs.Dismiss.Voice) then
		table.insert(texts, endingSpeech(defs.Dismiss.En))
	end
	if not hasFile(defs.Log.Voice) then
		table.insert(texts, endingSpeech(defs.Log.En))
	end
	for _, text in texts do
		task.wait(Config.Story.PrepareVoiceSeconds)
		if controllers.Audio then
			controllers.Audio.PrepareSpeech(text, StoryDefs.Voices[defs.SayAs])
		end
	end
end

function StoryScreen.Init(c: { [string]: any })
	controllers = c
end

return StoryScreen
