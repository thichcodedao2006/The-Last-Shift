--!strict
-- Controllers/Presentation/EndTransition (cụm K7 Trình bày) · màn thắng/thua và tổng kết đêm
-- (Nam 16/12, Trường 20/12; bản giấy "SHIFT REPORT" Tâm 22/12 theo bản web thử shift_report_anim.html)
-- NightState.Phase sang "Ended" thì chạy một chuỗi (bấm phím / chuột bất kỳ để nhảy tới cuối):
--   1. Trong game: thắng → ánh bình minh vàng cam dâng từ dưới; thua → viền đỏ + nhiễu sóng.
--   2. Màn hình tối dần thành nền bàn gỗ tối.
--   3. Tờ "SHIFT REPORT" (giấy của bảng giao ca: TopImage/RowImage/BottomImage) trượt lên:
--      đầu tờ + n mảnh dòng (mỗi người của đêm đúng một mảnh) + chân tờ, nên tờ dài ra theo số người ·
--      dòng lý do (NightState.ResultReason) viết ra từ trái sang · 3 chỉ số cả nhóm hiện lần lượt ·
--      từng người viết vào (tên mình mực đỏ, khoanh bút đỏ như "your task" ở bảng giao ca) ·
--      một dòng lương chung ở chân tờ đếm lên (PayrollService trả đều cả đội nên không có cột lương từng người) ·
--      con dấu SURVIVED / FAILED đập xuống, tờ giấy rung · dòng ca sau · đếm ngược về lobby.
--   Dữ liệu: NightState.Result, ResultReason, Summary (JSON, Services/Night/NightSummary), Player.LastPay* (PayrollService).
-- Server chờ NightProgress RESULT_SECONDS (20) giây rồi mới đưa về lobby; LOOK.LobbySeconds khớp số đó.
-- Lệnh thử (Studio, LOOK.Demo, chỉ ở máy mình, không cần hết đêm thật):
--   /ketthuc               thắng, lý do SafeHome, 3 người
--   /ketthuc thua          thua (AllDead)
--   /ketthuc thang BossWin 4 · /ketthuc thua NotHome 2      chọn lý do và số người (1–4)
--   /ketthuc tat           đóng màn thử
-- Hết đêm thật: /debug night end win | /debug night end lose (NightDirector).
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local RoleDefs = require(ReplicatedStorage.Shared.Defs.RoleDefs)

local EndTransition = {}

local LOOK = {
	DelaySeconds = 1.5, -- chờ chút sau khi hết đêm rồi mới chạy
	LobbySeconds = 20, -- = NightProgress RESULT_SECONDS
	DisplayOrder = 50,
	-- Giấy: 3 mảnh của bảng giao ca (TaskBoardUI LOOK), kéo theo bề rộng tờ
	TopImage = "rbxassetid://135371847140202", -- 780×188
	RowImage = "rbxassetid://123211978142578", -- 780×108
	BottomImage = "rbxassetid://83967703990005", -- 780×100
	RingImage = "rbxassetid://101147516042913", -- vòng khoanh đỏ (TaskBoardUI)
	-- Kích thước theo px khung 1920×1080. Tờ cao = Top + số người × dòng + Bottom, đứng giữa vùng cao Room
	-- (chừa đáy màn cho dòng đếm ngược về lobby). Ít người thì dòng cao lên tới RowMax, chữ trong dòng to theo,
	-- rồi cả tờ phóng thêm tối đa ZoomMax lần cho vừa Room.
	Sheet = { W = 1320, Top = 380, RowMin = 110, RowMax = 150, Bottom = 150, Room = 1008, Margin = 18, ZoomMax = 1.25 },
	MaxRows = 4, -- game 1–4 người
	Pad = 64,
	-- Đầu tờ: đinh ghim ở x 74–136 và 1184–1246, vạch kẻ in sẵn ở khoảng 88% chiều cao TopImage.
	-- Chữ căn trái từ X, chỉ số chia đều StatsW, con dấu nằm bên phải các chỉ số
	Head = {
		X = 152,
		W = 1020,
		Title = { Y = 34, H = 70, Size = 64 },
		Reason = { Y = 104, H = 62, Size = 58 },
		StatsW = 740,
		Stat = { Y = 190, H = 72, Size = 70 },
		StatLabel = { Y = 262, H = 44, Size = 40 },
	},
	Stamp = { X = 1085, Y = 238 }, -- tâm con dấu
	-- Một dòng người chơi: toạ độ tính từ đầu mảnh, ở chiều cao RowMin (dòng cao hơn thì phóng theo tỉ lệ)
	Row = {
		NameX = 16, -- thụt tên để vòng khoanh không chạm mép giấy
		Main = { Y = 5, H = 56, Size = 54 }, -- tên, các con số
		Label = { Y = 62, H = 34, Size = 31 }, -- vai, tên chỉ số
		Ring = { PadX = 26, PadY = 1, MinW = 150 }, -- khoanh quanh tên mình
	},
	-- Chân tờ: toạ độ tính từ đầu BottomImage; từ khoảng 100 trở xuống là mép giấy rách
	Foot = {
		Pay = { Y = 2, H = 62, Size = 48, CaptionW = 330, TotalSize = 62, TotalDrop = 8, TotalW = 260, DetailSize = 36 },
		Next = { Y = 60, H = 42, Size = 36 },
	},
	TitleFont = Font.new("rbxasset://fonts/families/SpecialElite.json"),
	HandFont = Font.new("rbxasset://fonts/families/PatrickHand.json"),
	PrintFont = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	Ink = Color3.fromRGB(43, 34, 25),
	Muted = Color3.fromRGB(122, 106, 85),
	Green = Color3.fromRGB(47, 107, 52),
	Red = Color3.fromRGB(168, 38, 28),
	Desk = Color3.fromRGB(18, 13, 9),
	Won = "SURVIVED",
	Lost = "FAILED",
	-- Nhịp (giây)
	EffectSeconds = 1.4,
	DimSeconds = 0.8,
	SheetSeconds = 0.7,
	StatGap = 0.22,
	RowGap = 0.65,
	PayCountSeconds = 1.1,
	Demo = true,
	-- Âm (Shared/Defs/AudioDefs, tạm dùng âm có sẵn)
	Sound = {
		Dawn = "End_Dawn",
		Fail = "End_Fail",
		Paper = "UI_CardIn",
		Scribble = "UI_TaskScribble",
		Tick = "End_Tick",
		Stamp = "End_Stamp",
	},
}

-- Một dòng dưới tiêu đề theo ResultReason; lý do không có ở đây thì bỏ trống
local REASON_TEXT: { [string]: string } = {
	BossWin = "Squad 9 is dismissed. Bonus pay earned.",
	BossLost = "By morning, no one was left in the trench.",
	SafeHome = "Everyone made it to a safe house.",
	NotHome = "Nobody reached a safe house before dawn.",
	Escaped = "You made it out at dawn.",
	NoneAtGate = "Nobody was at the gate at dawn.",
	AllDead = "Everyone lost their mind.",
	Empty = "Everyone left the shift.",
}

local player = Players.LocalPlayer
local audio: any = nil
local shownOnce = false
local gui: ScreenGui? = nil
local runId = 0

-- Dòng "ca sau" theo đêm và kết quả
local function nextShiftText(night: number, won: boolean): string
	if not won then
		return `Next: try Night {night} again`
	elseif night >= 2 then
		return "That was the last shift. Thanks for playing!"
	end
	return `Next shift: Night {night + 1} is now open`
end

local function hhmm(minute: number): string
	return string.format("%02d:%02d", minute // 60, math.floor(minute % 60))
end

local function decode(raw: any): { [string]: any }?
	if type(raw) ~= "string" then
		return nil
	end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, raw)
	return if ok and type(data) == "table" then data else nil
end

local function play(key: string)
	local id = (LOOK.Sound :: any)[key]
	if audio and audio.Play2D and id then
		audio.Play2D(id)
	end
end

-- Lương đêm nay: cả đội nhận như nhau. Demo ghi sẵn trong Summary.pay, thật thì Player.LastPay của mình
local function payNumber(s: { [string]: any }): number?
	local pay = if type(s.pay) == "number" then s.pay else player:GetAttribute("LastPay")
	return if type(pay) == "number" then pay else nil
end

-- Tiền từ đâu ra: "7 tasks x $40 + $100 bonus"
local function payDetail(s: { [string]: any }): string
	if type(s.payDetail) == "string" then
		return s.payDetail
	end
	local count = tonumber(player:GetAttribute("LastPayTaskCount")) or 0
	local taskPay = tonumber(player:GetAttribute("LastPayTasks")) or 0
	local bonus = tonumber(player:GetAttribute("LastPayBonus")) or 0
	local parts: { string } = {}
	if count > 0 then
		table.insert(parts, `{count} task{if count == 1 then "" else "s"} x ${math.floor(taskPay / count + 0.5)}`)
	end
	if bonus > 0 then
		table.insert(parts, `${bonus} bonus`)
	end
	return table.concat(parts, " + ")
end

-- ---------- dựng giao diện ----------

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

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.TextColor3 = LOOK.Ink
	t.FontFace = LOOK.HandFont
	t.TextTransparency = 1 -- hiện dần trong chuỗi
	t.Interactable = false
	for k, v in props do
		(t :: any)[k] = v
	end
	t.Parent = parent
	return t
end

local function fadeIn(obj: TextLabel, animated: boolean, seconds: number?)
	if animated then
		TweenService:Create(obj, TweenInfo.new(seconds or 0.4), { TextTransparency = 0 }):Play()
	else
		obj.TextTransparency = 0
	end
end

-- Hiện từ trái sang phải như đang viết (gradient trong suốt trượt qua)
local function reveal(obj: GuiObject, seconds: number)
	local g = Instance.new("UIGradient")
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(0.501, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	g.Offset = Vector2.new(-0.5, 0)
	g.Parent = obj
	local t = TweenService:Create(g, TweenInfo.new(seconds), { Offset = Vector2.new(0.52, 0) })
	t.Completed:Connect(function()
		g:Destroy()
	end)
	t:Play()
end

local function writeIn(obj: TextLabel, animated: boolean, seconds: number?)
	obj.TextTransparency = 0
	if animated then
		reveal(obj, seconds or 0.45)
	end
end

-- Đếm số chạy từ 0 lên; skip() làm tròn ngay
type Counter = { label: TextLabel, target: number, prefix: string }
local counters: { Counter } = {}

local function countUp(c: Counter, seconds: number, tick: boolean, myRun: number)
	table.insert(counters, c)
	task.spawn(function()
		local t0 = os.clock()
		local lastTick = 0
		while myRun == runId do
			local k = math.min(1, (os.clock() - t0) / seconds)
			c.label.Text = `{c.prefix}{math.floor(c.target * k + 0.5)}`
			if tick and os.clock() - lastTick > 0.07 and k < 1 then
				lastTick = os.clock()
				play("Tick")
			end
			if k >= 1 then
				break
			end
			RunService.Heartbeat:Wait()
		end
	end)
end

type Step = { delay: number, run: (animated: boolean) -> () }

local function close()
	runId += 1
	table.clear(counters)
	local g = gui
	if g then
		g:Destroy()
		gui = nil
	end
end

-- Dựng màn và chạy chuỗi. won / reason / data: kết quả thật hoặc dữ liệu thử
local function runSequence(won: boolean, reason: string, getData: () -> { [string]: any }?)
	close()
	runId += 1
	local myRun = runId
	local look = LOOK
	local camera = workspace.CurrentCamera
	local view = if camera then camera.ViewportSize else Vector2.new(1920, 1080)
	local fit = math.clamp(math.min(view.X / 1920, view.Y / 1080), 0.25, 1.4)

	local g = Instance.new("ScreenGui")
	g.Name = "ShiftReport"
	g.IgnoreGuiInset = true
	g.ResetOnSpawn = false
	g.DisplayOrder = look.DisplayOrder
	g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	g.Parent = player:WaitForChild("PlayerGui")
	gui = g

	local function full(name: string, color: Color3): Frame
		local f = Instance.new("Frame")
		f.Name = name
		f.Size = UDim2.fromScale(1, 1)
		f.BorderSizePixel = 0
		f.BackgroundColor3 = color
		f.BackgroundTransparency = 1
		f.Parent = g
		return f
	end

	-- 1. Hiệu ứng trong game
	local dawn = full("Dawn", Color3.new(1, 1, 1))
	dawn.BackgroundTransparency = 0
	local dawnGradient = Instance.new("UIGradient")
	dawnGradient.Rotation = -90 -- từ dưới lên
	dawnGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 207, 138)),
		ColorSequenceKeypoint.new(0.3, Color3.fromRGB(240, 163, 94)),
		ColorSequenceKeypoint.new(0.6, Color3.fromRGB(125, 90, 90)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(125, 90, 90)),
	})
	local function dawnAlpha(a: number)
		dawnGradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1 - 0.85 * a),
			NumberSequenceKeypoint.new(0.4, 1 - 0.55 * a),
			NumberSequenceKeypoint.new(0.85, 1),
			NumberSequenceKeypoint.new(1, 1),
		})
	end
	dawnAlpha(0)
	dawnGradient.Parent = dawn

	local blood = full("Blood", Color3.fromRGB(90, 5, 5))
	local edges: { Frame } = {}
	for _, spec in { { 0, -90 }, { 1, 90 }, { 2, 0 }, { 3, 180 } } do
		-- viền đỏ 4 cạnh: đậm ở mép, trong suốt dần vào giữa
		local e = full("Edge", Color3.fromRGB(110, 6, 6))
		local horizontal = spec[1] < 2
		e.Size = if horizontal then UDim2.fromScale(1, 0.35) else UDim2.fromScale(0.25, 1)
		e.Position = if spec[1] == 1 then UDim2.fromScale(0, 0.65) elseif spec[1] == 3 then UDim2.fromScale(0.75, 0) else UDim2.fromScale(0, 0)
		local eg = Instance.new("UIGradient")
		eg.Rotation = if spec[1] == 0 then 90 elseif spec[1] == 1 then -90 elseif spec[1] == 2 then 0 else 180
		eg.Transparency = NumberSequence.new(0, 1)
		eg.Parent = e
		table.insert(edges, e)
	end
	local static = full("Static", Color3.fromRGB(170, 170, 170))

	local desk = full("Desk", look.Desk)

	-- 2. Tờ báo cáo
	local sheet = look.Sheet
	local W = sheet.W
	local holder = frame("Holder", g, nil, Vector2.new(W, sheet.Top))
	holder.AnchorPoint = Vector2.new(0.5, 0)
	local scale = Instance.new("UIScale")
	scale.Scale = fit
	scale.Parent = holder
	local yIn = sheet.Margin * fit
	local yOut = view.Y + 40
	holder.Position = UDim2.new(0.5, 0, 0, yOut)

	local function piece(id: string, y: number, h: number)
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.Image = id
		img.ScaleType = Enum.ScaleType.Stretch
		img.Position = UDim2.fromOffset(0, y)
		img.Size = UDim2.fromOffset(W, h)
		img.Interactable = false
		img.Parent = holder
	end
	-- Ghép giấy khi đã biết số người: mỗi người đúng một mảnh dòng
	local rowH = sheet.RowMin
	local footY = sheet.Top + rowH
	local function buildSheet(people: number)
		local rows = math.clamp(people, 1, look.MaxRows)
		local space = sheet.Room - sheet.Margin - sheet.Top - sheet.Bottom
		rowH = math.floor(math.clamp(space / rows, sheet.RowMin, sheet.RowMax))
		footY = sheet.Top + rows * rowH
		local h = footY + sheet.Bottom
		piece(look.TopImage, 0, sheet.Top)
		for i = 1, rows do
			piece(look.RowImage, sheet.Top + (i - 1) * rowH, rowH)
		end
		piece(look.BottomImage, footY, sheet.Bottom)
		holder.Size = UDim2.fromOffset(W, h)
		local zoom = math.clamp((sheet.Room - sheet.Margin * 2) / h, 1, sheet.ZoomMax)
		scale.Scale = fit * zoom
		yIn = math.max(sheet.Margin, (sheet.Room - h * zoom) / 2) * fit
	end

	local pad = look.Pad
	local cw = W - pad * 2
	local steps: { Step } = {}
	local function step(delay: number, fn: (animated: boolean) -> ())
		table.insert(steps, { delay = delay, run = fn })
	end

	local head = look.Head
	local title = label(holder, {
		Text = "SHIFT REPORT",
		FontFace = look.TitleFont,
		TextSize = head.Title.Size,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(head.X, head.Title.Y),
		Size = UDim2.fromOffset(head.W, head.Title.H),
		TextTransparency = 0,
		ZIndex = 2,
	})
	local reasonLabel = label(holder, {
		Text = REASON_TEXT[reason] or "",
		TextSize = head.Reason.Size,
		TextColor3 = if won then look.Green else look.Red,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(head.X, head.Reason.Y),
		Size = UDim2.fromOffset(head.W, head.Reason.H),
		ZIndex = 2,
	})

	-- Con dấu: TextLabel có viền (UIStroke Border xoay theo nhãn)
	local stamp = label(holder, {
		Text = if won then look.Won else look.Lost,
		FontFace = look.TitleFont,
		TextSize = 60,
		TextColor3 = if won then look.Green else look.Red,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(look.Stamp.X, look.Stamp.Y),
		Size = UDim2.fromOffset(if won then 400 else 300, 86),
		Rotation = -14,
		ZIndex = 5,
	})
	local stampStroke = Instance.new("UIStroke")
	stampStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stampStroke.Color = stamp.TextColor3
	stampStroke.Thickness = 6
	stampStroke.Transparency = 1
	stampStroke.Parent = stamp
	local stampScale = Instance.new("UIScale")
	stampScale.Parent = stamp

	local lobbyLabel = Instance.new("TextLabel")
	lobbyLabel.BackgroundTransparency = 1
	lobbyLabel.AnchorPoint = Vector2.new(1, 1)
	lobbyLabel.Position = UDim2.new(1, -30 * fit, 1, -40 * fit)
	lobbyLabel.Size = UDim2.fromOffset(420 * fit, 26 * fit)
	lobbyLabel.FontFace = look.PrintFont
	lobbyLabel.TextSize = 22 * fit
	lobbyLabel.TextColor3 = Color3.fromRGB(233, 226, 208)
	lobbyLabel.TextXAlignment = Enum.TextXAlignment.Right
	lobbyLabel.TextTransparency = 1
	lobbyLabel.Parent = g
	local barBack = Instance.new("Frame")
	barBack.AnchorPoint = Vector2.new(1, 1)
	barBack.Position = UDim2.new(1, -30 * fit, 1, -28 * fit)
	barBack.Size = UDim2.fromOffset(420 * fit, 4 * fit)
	barBack.BorderSizePixel = 0
	barBack.BackgroundColor3 = Color3.fromRGB(233, 226, 208)
	barBack.BackgroundTransparency = 1
	barBack.Parent = g
	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(1, 1)
	barFill.BorderSizePixel = 0
	barFill.BackgroundColor3 = Color3.fromRGB(255, 170, 40)
	barFill.BackgroundTransparency = 1
	barFill.Parent = barBack
	local skipLabel = Instance.new("TextLabel")
	skipLabel.BackgroundTransparency = 1
	skipLabel.AnchorPoint = Vector2.new(0, 1)
	skipLabel.Position = UDim2.new(0, 30 * fit, 1, -28 * fit)
	skipLabel.Size = UDim2.fromOffset(300 * fit, 22 * fit)
	skipLabel.FontFace = look.PrintFont
	skipLabel.TextSize = 18 * fit
	skipLabel.TextColor3 = Color3.fromRGB(233, 226, 208)
	skipLabel.TextTransparency = 0.5
	skipLabel.TextXAlignment = Enum.TextXAlignment.Left
	skipLabel.Text = "click to skip"
	skipLabel.Parent = g

	-- Nhảy tới cuối: bấm phím / chuột
	local skipping = false
	local openedAt = os.clock()
	local skipConn = UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		local t = input.UserInputType
		if processed or os.clock() - openedAt < 0.3 then
			return -- đang gõ chat, hoặc cú bấm vừa mở màn
		end
		if t == Enum.UserInputType.Keyboard or t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			skipping = true
		end
	end)

	local function pause(seconds: number)
		local untilTime = os.clock() + seconds
		while not skipping and myRun == runId and os.clock() < untilTime do
			RunService.Heartbeat:Wait()
		end
	end

	-- ---- chuỗi ----
	-- 1. hiệu ứng trong game
	step(0, function(animated)
		if won then
			play("Dawn")
			if animated then
				local t0 = os.clock()
				task.spawn(function()
					while myRun == runId do
						local a = math.min(1, (os.clock() - t0) / look.EffectSeconds)
						dawnAlpha(a)
						if a >= 1 then
							break
						end
						RunService.Heartbeat:Wait()
					end
				end)
			else
				dawnAlpha(1)
			end
		else
			play("Fail")
			local info = TweenInfo.new(if animated then look.EffectSeconds else 0)
			TweenService:Create(blood, info, { BackgroundTransparency = 0.7 }):Play()
			for _, e in edges do
				TweenService:Create(e, info, { BackgroundTransparency = 0 }):Play()
			end
			-- nhiễu sóng chập chờn tới lúc tối màn
			task.spawn(function()
				local untilTime = os.clock() + look.EffectSeconds + look.DimSeconds
				while myRun == runId and os.clock() < untilTime and not skipping do
					static.BackgroundTransparency = 0.82 + math.random() * 0.15
					task.wait(0.05)
				end
				static.BackgroundTransparency = 1
			end)
		end
	end)
	-- 2. tối màn
	step(look.EffectSeconds, function(animated)
		TweenService:Create(desk, TweenInfo.new(if animated then look.DimSeconds else 0), { BackgroundTransparency = 0 }):Play()
	end)

	-- Chờ Summary (có thể tới sau Phase một chút) trước khi dựng phần số liệu
	local data: { [string]: any } = {}
	step(look.DimSeconds, function(animated)
		local t0 = os.clock()
		local d = getData()
		while d == nil and os.clock() - t0 < 3 and myRun == runId do
			RunService.Heartbeat:Wait()
			d = getData()
		end
		data = d or {}
		buildSheet(if type(data.list) == "table" then #data.list else 1)
		title.Text = `SHIFT REPORT · NIGHT {data.night or "?"}`
		play("Paper")
		TweenService:Create(holder, TweenInfo.new(if animated then look.SheetSeconds else 0, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Position = UDim2.new(0.5, 0, 0, yIn),
		}):Play()
	end)
	step(look.SheetSeconds + 0.05, function(animated)
		writeIn(reasonLabel, animated, 0.6)
		if animated then
			play("Scribble")
		end
	end)

	-- 3. số liệu: dựng khi tới bước này (data đã có)
	step(0.5, function(animated)
		local list = if type(data.list) == "table" then data.list else {}
		local survived = 0
		for _, e in list do
			if type(e) == "table" and e.survived then
				survived += 1
			end
		end
		local roll = data.rollCall
		local stats = {
			{ hhmm(tonumber(data.clock) or 0), "shift ended" },
			{ `{if won then #list else survived}/{#list}`, "made it" },
			{ if type(roll) == "table" then (if (roll.missed or 0) == 0 then "YES" else "NO") else "-", "roll call" },
		}
		local sw = head.StatsW / #stats
		for i, s in stats do
			local x = head.X + (i - 1) * sw
			local v = label(holder, {
				Text = s[1],
				FontFace = look.TitleFont,
				TextSize = head.Stat.Size,
				TextXAlignment = Enum.TextXAlignment.Left,
				Position = UDim2.fromOffset(x, head.Stat.Y),
				Size = UDim2.fromOffset(sw, head.Stat.H),
				ZIndex = 2,
			})
			local l = label(holder, {
				Text = s[2],
				TextSize = head.StatLabel.Size,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextColor3 = look.Muted,
				Position = UDim2.fromOffset(x, head.StatLabel.Y),
				Size = UDim2.fromOffset(sw, head.StatLabel.H),
				ZIndex = 2,
			})
			if animated then
				task.delay((i - 1) * look.StatGap, function()
					fadeIn(v, true)
					fadeIn(l, true)
				end)
			else
				fadeIn(v, false)
				fadeIn(l, false)
			end
		end
	end)

	-- Một dòng: tên + vai | tasks | helped | caught | revived | sanity (tên chỉ số ghi ngay dưới con số)
	local cols = { 0.36, 0.128, 0.128, 0.128, 0.128, 0.128 }
	local captions = { "tasks", "helped", "caught", "revived", "sanity" }
	local function colX(i: number): (number, number)
		local x = 0
		for k = 1, i - 1 do
			x += cols[k]
		end
		return pad + x * cw, cols[i] * cw
	end
	-- Từng người: người thứ index nằm trong mảnh dòng thứ index
	for index = 1, look.MaxRows do
		step(if index == 1 then 3 * look.StatGap + 0.45 else look.RowGap, function(animated)
			local list = if type(data.list) == "table" then data.list else {}
			local entry = list[index]
			if type(entry) ~= "table" then
				return
			end
			local y = sheet.Top + (index - 1) * rowH
			local k = rowH / sheet.RowMin -- dòng cao hơn thì chữ to theo
			local main, small, ring = look.Row.Main, look.Row.Label, look.Row.Ring
			local mine = tonumber(entry.userId) == player.UserId
			local dim = not won and not entry.survived and not mine
			local fade = if dim then 0.5 else 0
			local x1, w1 = colX(1)
			x1 += look.Row.NameX
			w1 -= look.Row.NameX + ring.PadX
			local nameText = tostring(entry.name or "?") .. (if entry.missedRollCall then " *" else "")
			local nameLen = math.max(1, utf8.len(nameText) or #nameText)
			-- Tên dài thì co chữ cho vừa cột (chữ viết tay rộng khoảng 0,46 cỡ chữ mỗi ký tự)
			local nameSize = math.min(main.Size * k, w1 / (0.46 * nameLen))
			local name = label(holder, {
				Text = nameText,
				TextSize = nameSize,
				TextColor3 = if mine then look.Red else look.Ink,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Position = UDim2.fromOffset(x1, y + main.Y * k),
				Size = UDim2.fromOffset(w1, main.H * k),
				ZIndex = 2,
			})
			local roleDef = RoleDefs[tostring(entry.role)]
			local role = label(holder, {
				Text = if roleDef then roleDef.Name else "",
				TextSize = small.Size * k,
				TextColor3 = look.Muted,
				TextXAlignment = Enum.TextXAlignment.Left,
				Position = UDim2.fromOffset(x1, y + small.Y * k),
				Size = UDim2.fromOffset(w1, small.H * k),
				ZIndex = 2,
			})
			if mine then
				local circle = Instance.new("ImageLabel")
				circle.Name = "Me"
				circle.BackgroundTransparency = 1
				circle.Image = look.RingImage
				circle.ScaleType = Enum.ScaleType.Stretch
				local ringW = math.max(ring.MinW, 0.46 * nameSize * nameLen + ring.PadX * 2)
				circle.Position = UDim2.fromOffset(x1 - ring.PadX, y + (main.Y - ring.PadY) * k)
				circle.Size = UDim2.fromOffset(ringW, (main.H + ring.PadY * 2) * k)
				circle.Interactable = false
				circle.ZIndex = 3
				circle.Parent = holder
				if animated then
					reveal(circle, 0.6)
				end
			end
			writeIn(name, animated)
			name.TextTransparency = fade
			fadeIn(role, animated)
			if animated then
				play("Scribble")
			end
			for i, text in captions do
				local x, w = colX(i + 1)
				local caption = label(holder, {
					Text = text,
					TextSize = small.Size * k,
					TextColor3 = look.Muted,
					Position = UDim2.fromOffset(x, y + small.Y * k),
					Size = UDim2.fromOffset(w, small.H * k),
					ZIndex = 2,
				})
				fadeIn(caption, animated)
			end
			local values = {
				tostring(entry.tasks or 0),
				tostring(entry.helped or 0),
				tostring(entry.caught or 0),
				tostring(entry.revives or 0),
				if entry.sanity ~= nil then tostring(entry.sanity) else "-",
			}
			for i, v in values do
				local x, w = colX(i + 1)
				local cell = label(holder, {
					Text = v,
					TextSize = main.Size * k,
					Position = UDim2.fromOffset(x, y + main.Y * k),
					Size = UDim2.fromOffset(w, main.H * k),
					ZIndex = 2,
				})
				if animated then
					task.delay(0.15 + i * 0.06, function()
						TweenService:Create(cell, TweenInfo.new(0.3), { TextTransparency = fade }):Play()
					end)
				else
					cell.TextTransparency = fade
				end
			end
		end)
	end

	-- Lương chung: một dòng cho cả đội
	step(look.RowGap + 0.3, function(animated)
		local people = if type(data.list) == "table" then #data.list else 1
		local foot = look.Foot.Pay
		local y = footY + foot.Y
		local caption = label(holder, {
			Text = if people > 1 then "Everyone earned" else "You earned",
			TextSize = foot.Size,
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromOffset(pad, y),
			Size = UDim2.fromOffset(foot.CaptionW, foot.H),
			ZIndex = 2,
		})
		local total = label(holder, {
			Text = "-",
			FontFace = look.TitleFont,
			TextSize = foot.TotalSize,
			TextColor3 = look.Green,
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromOffset(pad + foot.CaptionW, y + foot.TotalDrop),
			Size = UDim2.fromOffset(foot.TotalW, foot.H),
			ZIndex = 2,
		})
		local detailX = foot.CaptionW + foot.TotalW
		local detail = label(holder, {
			Text = payDetail(data),
			TextSize = foot.DetailSize,
			TextColor3 = look.Muted,
			TextXAlignment = Enum.TextXAlignment.Right,
			Position = UDim2.fromOffset(pad + detailX, y),
			Size = UDim2.fromOffset(cw - detailX, foot.H),
			ZIndex = 2,
		})
		fadeIn(caption, animated)
		fadeIn(total, animated)
		fadeIn(detail, animated)
		local pay = payNumber(data)
		if pay then
			if animated then
				countUp({ label = total, target = pay, prefix = "$" }, look.PayCountSeconds, true, myRun)
			else
				total.Text = `${pay}`
			end
		elseif myRun == runId then
			-- Lương tới muộn (LastPay ghi sau cùng, các LastPay* khác đã có)
			local conn: RBXScriptConnection
			conn = player:GetAttributeChangedSignal("LastPay"):Connect(function()
				conn:Disconnect()
				local late = payNumber(data)
				if late and total.Parent then
					total.Text = `${late}`
					detail.Text = payDetail(data)
				end
			end)
		end
	end)

	-- Con dấu
	step(look.PayCountSeconds + 0.2, function(animated)
		stamp.TextTransparency = 0.12
		stampStroke.Transparency = 0.12
		if animated then
			stampScale.Scale = 2.6
			local t = TweenService:Create(stampScale, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 1 })
			t.Completed:Connect(function()
				play("Stamp")
				-- rung tờ giấy
				task.spawn(function()
					for _, dx in { -9, 7, -5, 3, 0 } do
						holder.Position = UDim2.new(0.5, dx * fit, 0, yIn + (dx / 2) * fit)
						task.wait(0.05)
					end
				end)
			end)
			t:Play()
		else
			stampScale.Scale = 1
		end
	end)

	-- Ca sau + đếm ngược về lobby
	step(0.7, function(animated)
		local nextLabel = label(holder, {
			Text = nextShiftText(tonumber(data.night) or 1, won),
			TextSize = look.Foot.Next.Size,
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromOffset(pad, footY + look.Foot.Next.Y),
			Size = UDim2.fromOffset(cw, look.Foot.Next.H),
			ZIndex = 2,
		})
		writeIn(nextLabel, animated)
	end)
	local startedAt = os.clock()
	step(0.4, function(_animated)
		lobbyLabel.TextTransparency = 0.15
		barBack.BackgroundTransparency = 0.8
		barFill.BackgroundTransparency = 0
		skipLabel.Visible = false
		skipConn:Disconnect()
		task.spawn(function()
			while myRun == runId do
				local left = math.max(0, look.LobbySeconds - (os.clock() - startedAt))
				lobbyLabel.Text = `Returning to lobby in {math.ceil(left)}s`
				barFill.Size = UDim2.fromScale(left / look.LobbySeconds, 1)
				if left <= 0 then
					break
				end
				task.wait(0.1)
			end
		end)
	end)

	-- Chạy: đang bỏ qua thì không chờ, các bước hiện ngay
	task.spawn(function()
		for _, s in steps do
			if myRun ~= runId then
				return
			end
			pause(s.delay)
			s.run(not skipping)
		end
		-- đã bỏ qua giữa chừng: chốt mọi số đang đếm
		if skipping then
			for _, c in counters do
				c.label.Text = `{c.prefix}{c.target}`
			end
		end
	end)
	-- bỏ qua lúc số đang đếm
	task.spawn(function()
		while myRun == runId and not skipping do
			RunService.Heartbeat:Wait()
		end
		if myRun == runId then
			holder.Position = UDim2.new(0.5, 0, 0, yIn)
			for _, c in counters do
				c.label.Text = `{c.prefix}{c.target}`
			end
		end
	end)
end

-- ---------- dữ liệu thử ----------

local function demoData(won: boolean, count: number): { [string]: any }
	local people = {
		{ player.DisplayName, "Guard", 3, 1, 0, 1, 62, player.UserId },
		{ "Nam", "Medic", 2, 2, 1, 2, 41, -1 },
		{ "Thanh", "Runner", 1, 0, 2, 0, 18, -2 },
		{ "Truong", "Guard", 2, 1, 1, 1, 55, -3 },
	}
	local list = {}
	local tasks = 0
	for i = 1, math.clamp(count, 1, 4) do
		local p = people[i]
		tasks += p[3] :: number
		table.insert(list, {
			name = p[1],
			role = p[2],
			tasks = p[3],
			helped = p[4],
			caught = p[5],
			revives = p[6],
			sanity = if won then p[7] else 0,
			userId = p[8],
			survived = won or i == 1,
		})
	end
	local bonus = if won then Config.Shop.WinBonus else 0
	return {
		night = 1,
		won = won,
		clock = if won then 358 else 252,
		tasksDone = tasks,
		list = list,
		rollCall = { missed = if won then 0 else 1 },
		pay = tasks * Config.Shop.PayPerTask + bonus,
		payDetail = `{tasks} tasks x ${Config.Shop.PayPerTask}{if won then ` + ${bonus} bonus` else ""}`,
	}
end

local function demoCommand()
	local command = Instance.new("TextChatCommand")
	command.Name = "ShiftReportDemoCommand"
	command.PrimaryAlias = "/ketthuc"
	command.Triggered:Connect(function(_source: TextSource, message: string)
		local args = string.split(message, " ")
		local mode = string.lower(args[2] or "thang")
		if mode == "tat" then
			close()
			return
		end
		local won = mode ~= "thua"
		local reason = args[3] or (if won then "SafeHome" else "AllDead")
		local count = tonumber(args[4]) or 3
		local data = demoData(won, count)
		runSequence(won, reason, function()
			return data
		end)
	end)
	command.Parent = TextChatService
end

-- ---------- vào / ra ----------

local function show(nightState: Instance)
	if shownOnce then
		return
	end
	shownOnce = true
	task.wait(LOOK.DelaySeconds)
	local won = nightState:GetAttribute("Result") == "Won"
	local reason = nightState:GetAttribute("ResultReason")
	runSequence(won, if type(reason) == "string" then reason else "", function()
		return decode(nightState:GetAttribute("Summary"))
	end)
end

function EndTransition.Init(controllers: { [string]: any })
	audio = controllers.Audio
end

function EndTransition.Start()
	if LOOK.Demo then
		demoCommand()
	end
	local nightState = ReplicatedStorage:WaitForChild("NightState")
	local function check()
		if nightState:GetAttribute("Phase") == "Ended" then
			task.spawn(show, nightState)
		end
	end
	nightState:GetAttributeChangedSignal("Phase"):Connect(check)
	check()
end

return EndTransition
