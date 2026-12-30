--!strict
-- Controllers/Presentation/Story (cụm K7 Trình bày, Tiến 25/12) · phát cốt truyện Tiểu đội 9 bằng chữ và tiếng
-- Chỉ đọc trạng thái có sẵn (docs/contracts.md), không gửi gì lên server, không đổi quái, task hay đồng hồ.
-- Câu chữ và lúc phát nằm ở Shared/Defs/StoryDefs; số giây, khoảng cách ở Config.Story.
--   NightState.Phase "Night"   → [Đêm 1: năm câu mở đầu, StoryScreen] → thẻ đầu đêm → băng chú Tư
--   NightState.Clock           → tiếng vọng theo giờ. So giờ cũ với giờ mới, vì xong một task đồng hồ nhảy 18 phút
--   TaskNode.Done              → manh mối của bước vừa xong, chỉ người ở gần thấy
--   Fx "Caught", Fx "Scare"    → câu theo loại quái, hiện khi cảnh bắt xong và mình đã gục
--   NightState.RollCallDoneAt  → "LE HOAI AN", "NO ANSWER"
--   NightState.Assemble, BossState, Player.BossCarry → lời chú Tư, loa, tên người lính trên bộ quân trang vừa nhận
--   NightState.Phase "Ended"   → câu dưới màn tổng kết; thắng boss thì chạy màn kết (StoryScreen)
-- Phụ đề xếp hàng, một lúc một câu: loa > chú Tư > manh mối > tiếng vọng. Đang bị dí hay đang gục thì câu dừng lại,
-- hết mới nói tiếp (trừ câu Urgent); đang mở bảng hay mini game cũng chờ, lâu nhất PanelWaitSeconds.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local AudioDefs = require(ReplicatedStorage.Shared.Defs.AudioDefs)
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local StoryDefs = require(ReplicatedStorage.Shared.Defs.StoryDefs)

type Cue = StoryDefs.Cue
type Entry = { cue: Cue, at: number, panelUntil: number? } -- at: câu kế tiếp trong cue.Lines

local Story = {}

local STORY = Config.Story
local PREPARE_NEXT_DELAY = 1.5 -- giây: câu đang nói tạo giọng xong rồi mới tạo câu kế

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	Order = 8, -- trên sổ, sơ đồ, bảng giao ca, thẻ việc mới (3–7); dưới các cảnh hù (40)
	EndOrder = 1002, -- trên màn tổng kết (LoadingScreen 1000)
	DesignSize = Vector2.new(1920, 1080), -- co giãn giống HUD/init
	MinScale = 0.5,
	MaxScale = 1.4,
	Font = Font.new("rbxasset://fonts/families/SpecialElite.json"),
	Ink = Color3.fromRGB(232, 223, 200),
	Echo = Color3.fromRGB(168, 178, 190), -- tiếng vọng: nhạt và lạnh hơn lời đang nói thật
	Red = Color3.fromRGB(230, 86, 74),
	SpeakerHex = "#F0C45C",
	EchoSpeakerHex = "#8C96A3",
	StrokeTransparency = 0.15,
	Subtitle = { Y = 0.685, EndY = 0.965, Width = 1040, Height = 84, Size = 28 }, -- Y: mép dưới; trên vòng giữ E (0,75)
	Card = { Y = 0.34, Width = 1300, Size = 54, SubSize = 32 },
	Caught = { Y = 0.42, Width = 1100, Size = 36 },
	FadeSeconds = 0.25,
}

local player = Players.LocalPlayer
local controllers: { [string]: any } = {}
local nightState: Instance

local gui: ScreenGui
local subtitle: TextLabel
local subtitleFrame: Frame
local cardTitle: TextLabel
local cardSub: TextLabel
local caughtLabel: TextLabel

local queue: { Entry } = {}
local played: { [string]: boolean } = {}
local generation = 0 -- tăng thì câu đang nói dừng ngay (hết đêm)
local lastClock = 0
local lastEchoAt = -math.huge
local chaseEndedAt = -math.huge
local caughtToken = 0
local caughtBusy = false -- đang có câu bị bắt chờ hiện hoặc đang hiện
local cardToken = 0

-- Giao diện ------------------------------------------------------------------

local function newBox(name: string, y: number, anchorY: number, size: Vector2): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundTransparency = 1
	frame.AnchorPoint = Vector2.new(0.5, anchorY)
	frame.Position = UDim2.fromScale(0.5, y)
	frame.Size = UDim2.fromOffset(size.X, size.Y)
	local scale = Instance.new("UIScale")
	scale.Name = "Fit"
	scale.Parent = frame
	frame.Parent = gui
	return frame
end

local function newLabel(parent: Instance, name: string, textSize: number, align: Enum.TextYAlignment): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.FontFace = LOOK.Font
	label.TextSize = textSize
	label.TextColor3 = LOOK.Ink
	label.TextStrokeColor3 = Color3.new(0, 0, 0)
	label.TextTransparency = 1
	label.TextStrokeTransparency = 1
	label.TextWrapped = true
	label.TextYAlignment = align
	label.Text = ""
	label.Parent = parent
	return label
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "Story"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = LOOK.Order
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local s = LOOK.Subtitle
	subtitleFrame = newBox("Subtitle", s.Y, 1, Vector2.new(s.Width, s.Height))
	subtitle = newLabel(subtitleFrame, "Text", s.Size, Enum.TextYAlignment.Bottom)
	subtitle.RichText = true

	local c = LOOK.Card
	local card = newBox("Card", c.Y, 0.5, Vector2.new(c.Width, c.Size + c.SubSize + 24))
	cardTitle = newLabel(card, "Title", c.Size, Enum.TextYAlignment.Center)
	cardTitle.Size = UDim2.new(1, 0, 0, c.Size + 10)
	cardSub = newLabel(card, "Sub", c.SubSize, Enum.TextYAlignment.Center)
	cardSub.Position = UDim2.fromOffset(0, c.Size + 14)
	cardSub.Size = UDim2.new(1, 0, 0, c.SubSize + 10)
	cardSub.TextColor3 = LOOK.Red

	local k = LOOK.Caught
	caughtLabel = newLabel(newBox("Caught", k.Y, 0.5, Vector2.new(k.Width, k.Size + 14)), "Text", k.Size, Enum.TextYAlignment.Center)
end

local function rescale()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local view = camera.ViewportSize
	local fit = math.min(view.X / LOOK.DesignSize.X, view.Y / LOOK.DesignSize.Y)
	for _, frame in gui:GetChildren() do
		local scale = frame:FindFirstChild("Fit")
		if scale and scale:IsA("UIScale") then
			scale.Scale = math.clamp(fit, LOOK.MinScale, LOOK.MaxScale)
		end
	end
end

local function show(label: TextLabel, on: boolean, seconds: number?)
	TweenService:Create(label, TweenInfo.new(seconds or LOOK.FadeSeconds), {
		TextTransparency = if on then 0 else 1,
		TextStrokeTransparency = if on then LOOK.StrokeTransparency else 1,
	}):Play()
end

local function escape(text: string): string
	return (string.gsub(string.gsub(text, "&", "&amp;"), "<", "&lt;"))
end

local function setSubtitle(speaker: string?, text: string, echo: boolean)
	local prefix = ""
	if speaker then
		local hex = if echo then LOOK.EchoSpeakerHex else LOOK.SpeakerHex
		prefix = `<font color="{hex}">{escape(speaker)}:</font>  `
	end
	subtitle.TextColor3 = if echo then LOOK.Echo else LOOK.Ink
	subtitle.Text = prefix .. escape(text)
	show(subtitle, true)
end

-- Thẻ giữa màn hình; trả về false nếu có thẻ khác chen vào hoặc hết đêm
local function holdCard(token: number, seconds: number): boolean
	task.wait(seconds)
	return token == cardToken
end

local function openCard(title: string): number
	cardToken += 1
	cardTitle.Text = title
	cardSub.TextTransparency = 1
	cardSub.TextStrokeTransparency = 1
	show(cardTitle, true, 0.5)
	return cardToken
end

local function closeCard()
	cardToken += 1
	show(cardTitle, false, 0.5)
	show(cardSub, false, 0.5)
end

-- Âm -------------------------------------------------------------------------

-- Mã âm chưa có trong AudioDefs hoặc chưa có file: coi như không có, để Audio khỏi cảnh báo
local function hasSound(id: string?): boolean
	local def = if id then AudioDefs.Sounds[id] else nil
	return def ~= nil and def.Asset ~= ""
end

local function playSound(id: string?): any
	if id and hasSound(id) and controllers.Audio then
		return controllers.Audio.Play2D(id)
	end
	return nil
end

-- Mọi mã giọng thoại trong một bảng của StoryDefs (khoá Voice, CallVoice, AnswerVoice, TakeVoice), để tải sẵn
local function collectVoices(t: any, into: { string })
	for key, value in t do
		if type(value) == "table" then
			if key == "CallVoice" or key == "AnswerVoice" or key == "TakeVoice" then
				for _, id in value do
					table.insert(into, id)
				end
			else
				collectVoices(value, into)
			end
		elseif key == "Voice" then
			table.insert(into, value)
		end
	end
end

-- Giọng máy khi câu chưa có file tiếng. Người nói không có trong StoryDefs.Voices thì im
local function voiceOf(cue: Cue, line: StoryDefs.Line): (StoryDefs.Voice?, string)
	local who = line.SayAs or line.Speaker or cue.Speaker
	return if who then StoryDefs.Voices[who] else nil, line.Say or line.En
end

local function speak(who: string, text: string)
	local voice = StoryDefs.Voices[who]
	if voice and controllers.Audio then
		controllers.Audio.Speak(text, voice)
	end
end

-- Hàng đợi phụ đề ---------------------------------------------------------------

local function nightNumber(): number
	local night = nightState:GetAttribute("Night")
	return if type(night) == "number" then night else 1
end

local function phaseIs(phase: string): boolean
	return nightState:GetAttribute("Phase") == phase
end

local function isChased(): boolean
	local kind = player:GetAttribute("ChasedBy")
	return type(kind) == "string" and kind ~= ""
end

local function push(cue: Cue)
	if played[cue.Id] then
		return
	end
	local worth = hasSound(cue.Voice)
	for _, line in cue.Lines do
		worth = worth or line.En ~= "" or line.Say ~= nil
	end
	if worth then
		played[cue.Id] = true
		table.insert(queue, { cue = cue, at = 1 })
	end
end

local function dropEchoes()
	for i = #queue, 1, -1 do
		if queue[i].cue.Echo then
			table.remove(queue, i)
		end
	end
end

-- Câu này lúc này có phải chờ không
local function blocked(entry: Entry): boolean
	local cue = entry.cue
	if cue.Urgent then
		return false
	end
	if isChased() or player:GetAttribute("State") == "Downed" or os.clock() - chaseEndedAt < STORY.QuietAfterChaseSeconds then
		return true
	end
	if cue.Echo then
		if entry.at == 1 and os.clock() - lastEchoAt < STORY.EchoGapSeconds then
			return true
		end
		-- Đang có sự kiện thì tiếng vọng nhường chỗ cho lời báo trên màn hình
		for _, name in { "PowerWarnAt", "PowerFixBy", "RollCallBy" } do
			if nightState:GetAttribute(name) ~= nil then
				return true
			end
		end
	end
	if controllers.Cursor and controllers.Cursor.IsFree() then
		local untilAt = entry.panelUntil or os.clock() + STORY.PanelWaitSeconds
		entry.panelUntil = untilAt
		return os.clock() < untilAt
	end
	entry.panelUntil = nil
	return false
end

-- Có câu gấp hơn đang chờ thì câu đang nói nhường
local function outranked(entry: Entry): boolean
	for _, other in queue do
		if other.cue.Urgent and other.cue.Priority > entry.cue.Priority then
			return true
		end
	end
	return false
end

local function takeNext(): Entry?
	local best: number? = nil
	for i, entry in queue do
		if not blocked(entry) and (best == nil or entry.cue.Priority > queue[best].cue.Priority) then
			best = i
		end
	end
	return if best then table.remove(queue, best) else nil
end

local function talk(entry: Entry)
	local cue = entry.cue
	local started = generation
	local voiced = entry.at == 1 and hasSound(cue.Voice)
	if cue.Echo then
		lastEchoAt = os.clock()
	end
	local file: any = nil
	if entry.at == 1 then
		playSound(cue.Sound)
		file = playSound(cue.Voice)
	end
	while entry.at <= #cue.Lines do
		local line = cue.Lines[entry.at]
		entry.at += 1
		if line.En ~= "" then
			setSubtitle(line.Speaker or cue.Speaker, line.En, cue.Echo == true)
		end
		local spoken: any = nil
		if not hasSound(cue.Voice) and controllers.Audio then
			local voice, text = voiceOf(cue, line)
			if voice and text ~= "" then
				spoken = controllers.Audio.Speak(text, voice, if cue.Echo then STORY.EchoVoiceVolume else 1)
			end
			local following = cue.Lines[entry.at]
			if following then
				local nextVoice, nextText = voiceOf(cue, following)
				if nextVoice and nextText ~= "" then
					-- Tạo hai giọng cùng lúc thì Roblox từ chối câu sau
					task.delay(PREPARE_NEXT_DELAY, controllers.Audio.PrepareSpeech, nextText, nextVoice)
				end
			end
		end
		local untilAt = os.clock() + line.Seconds
		-- Giọng máy chưa đọc xong thì giữ chữ thêm chút
		while os.clock() < untilAt or (spoken and spoken:IsPlaying() and os.clock() < untilAt + STORY.VoiceExtraSeconds) do
			task.wait(0.1)
			if started ~= generation then
				if spoken then
					spoken:Stop(0.3)
				end
				if file then
					file:Stop(0.3)
				end
				return -- hết đêm: chỗ gọi đã dọn chữ
			end
		end
		show(subtitle, false)
		task.wait(LOOK.FadeSeconds)
		if started ~= generation then
			return
		end
		-- Có giọng thì chữ phải chạy theo file tiếng; chỉ có chữ thì dừng lại được giữa chừng
		if not voiced and entry.at <= #cue.Lines and (blocked(entry) or outranked(entry)) then
			table.insert(queue, 1, entry)
			return
		end
	end
end

local function runQueue()
	while true do
		local entry = takeNext()
		if entry then
			talk(entry)
			task.wait(STORY.GapSeconds)
		else
			task.wait(0.2)
		end
	end
end

-- Đầu đêm, theo giờ -------------------------------------------------------------

local function clockNow(): number
	local value = nightState:GetAttribute("Clock")
	return if type(value) == "number" then value else 0
end

local function onNight()
	local night = nightNumber()
	local delaySeconds = Config.Night.StartDelayByNight[night] or 0
	if STORY.Intro.Nights[night] and delaySeconds > 0 then
		-- StartAt ghi sau Phase một chút (bốc task xong mới ghi); vào muộn lúc đồng hồ đã chạy thì không có nữa
		local giveUp = os.clock() + 5
		while nightState:GetAttribute("StartAt") == nil and clockNow() == 0 and os.clock() < giveUp do
			task.wait()
		end
		local startAt = nightState:GetAttribute("StartAt")
		if type(startAt) == "number" then
			controllers.StoryScreen.Intro(startAt)
			while nightState:GetAttribute("StartAt") ~= nil do
				task.wait(0.1) -- bỏ qua sớm thì đọc bảng task, chờ đồng hồ chạy
			end
		end
	end
	if not phaseIs("Night") or clockNow() > STORY.LateMinutes then
		return
	end
	local token = openCard(StoryDefs.NightCard[night] or "")
	if holdCard(token, STORY.CardSeconds) then
		closeCard()
		task.wait(0.5)
	end
	local opening = StoryDefs.Opening[night]
	if opening and phaseIs("Night") then
		push(opening)
	end
end

local function onClock()
	local now, from = clockNow(), lastClock
	lastClock = now
	if now <= from or not phaseIs("Night") then
		return
	end
	for _, item in StoryDefs.Clock[nightNumber()] or {} do
		if from < item.Minute and item.Minute <= now then
			push(item.Cue)
		end
	end
end

-- Manh mối của bước task -----------------------------------------------------------

local function near(node: Instance): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root ~= nil
		and root:IsA("BasePart")
		and node:IsA("BasePart")
		and (node.Position - root.Position).Magnitude <= STORY.ClueRange
end

-- Mọi vật được bốc của bước này đã xong chưa
local function stepFinished(group: string, step: number): boolean
	for _, node in CollectionService:GetTagged("TaskNode") do
		if node:GetAttribute("Nhom") == group
			and node:GetAttribute("Step") == step
			and node:GetAttribute("Active") == true
			and node:GetAttribute("Done") ~= true then
			return false
		end
	end
	return true
end

local function onNodeDone(node: Instance)
	if node:GetAttribute("Done") ~= true or not phaseIs("Night") then
		return
	end
	for _, item in StoryDefs.TaskSteps[nightNumber()] or {} do
		if node:GetAttribute("Nhom") == item.Group
			and node:GetAttribute("Step") == item.Step
			and (item.Any or stepFinished(item.Group, item.Step))
			and near(node) then
			push(item.Cue)
		end
	end
end

local function watchNode(node: Instance)
	for _, list in StoryDefs.TaskSteps do
		for _, item in list do
			if node:GetAttribute("Nhom") == item.Group and node:GetAttribute("Step") == item.Step then
				node:GetAttributeChangedSignal("Done"):Connect(function()
					onNodeDone(node)
				end)
				return
			end
		end
	end
end

-- Bị bắt, điểm danh ---------------------------------------------------------------

-- key: loại quái trong StoryDefs.Caught. Cảnh bắt dài `seconds` giây; thoát được (pháo chuột) thì không hiện.
-- Hai con ra tay gần như cùng lúc (Shade bắt khi đang nhìn kệ rung) thì chỉ con đầu tiên có câu
local function showCaught(key: string, seconds: number)
	local text = (StoryDefs.Caught[nightNumber()] or {})[key]
	if text == nil or caughtBusy then
		return
	end
	caughtBusy = true
	local token = caughtToken
	task.wait(seconds)
	local giveUp = os.clock() + 1.5
	while token == caughtToken and player:GetAttribute("State") ~= "Downed" and os.clock() < giveUp do
		task.wait(0.1)
	end
	if token == caughtToken and player:GetAttribute("State") == "Downed" then
		caughtLabel.Text = text
		show(caughtLabel, true)
		task.wait(STORY.CaughtSeconds)
		show(caughtLabel, false)
	end
	caughtBusy = false
end

local function onFx(kind: any, first: any, second: any)
	if kind == "Caught" and typeof(first) == "Instance" then
		local monster = first:GetAttribute("Kind")
		if type(monster) == "string" then
			showCaught(string.match(monster, "^%a+") or monster, if type(second) == "number" then second else 0)
		end
	elseif kind == "Scare" and first == "Door" and player:GetAttribute("BossIn") == true then
		showCaught("An", Config.Boss.HauntDownDelay) -- trong trận boss chỉ có An lao ra từ kệ đang rung
	end
end

local function onRollCallDone()
	local doneAt = nightState:GetAttribute("RollCallDoneAt")
	if type(doneAt) ~= "number" or not phaseIs("Night") then
		return
	end
	local spec = STORY.RollCall
	local missedAt = player:GetAttribute("RollCallMissedAt")
	local missed = type(missedAt) == "number" and math.abs(doneAt - missedAt) < 2
	task.wait(if missed then spec.MissedDelaySeconds else spec.DelaySeconds)
	if not phaseIs("Night") then
		return
	end
	playSound(StoryDefs.RollCall.Sound)
	if hasSound(StoryDefs.RollCall.Voice) then
		playSound(StoryDefs.RollCall.Voice)
	else
		speak(StoryDefs.RollCall.SayAs, StoryDefs.RollCall.Say)
	end
	local token = openCard(StoryDefs.RollCall.Name)
	if not holdCard(token, spec.NameSeconds) then
		return
	end
	cardSub.Text = StoryDefs.RollCall.NoAnswer
	show(cardSub, true, 0.5)
	if holdCard(token, spec.NoAnswerSeconds) then
		closeCard()
	end
end

-- Trận boss ---------------------------------------------------------------------

-- Bộ vừa nhặt là đồ của ai: bộ thứ mấy của cả nhóm thì lấy tên thứ mấy trong bảy tên
local function packOwner(): string
	local total = 0
	for _, p in Players:GetPlayers() do
		local count = p:GetAttribute("BossCarry")
		if p:GetAttribute("BossIn") == true and type(count) == "number" then
			total += count
		end
	end
	return StoryDefs.Squad[(math.max(total, 1) - 1) % #StoryDefs.Squad + 1]
end

local function watchBoss(boss: Instance)
	local function fighting(): boolean
		return boss:GetAttribute("Phase") == "Fight" and player:GetAttribute("BossIn") == true
	end
	boss:GetAttributeChangedSignal("Phase"):Connect(function()
		if fighting() then
			dropEchoes()
			push(StoryDefs.Boss.Start)
			if boss:GetAttribute("Attempt") == 1 then
				task.spawn(controllers.StoryScreen.PrepareEnding)
			end
		end
	end)
	for name, cue in { CutWarn = StoryDefs.Boss.Planes, CutOff = StoryDefs.Boss.LightsOut } do
		boss:GetAttributeChangedSignal(name):Connect(function()
			local lamps = boss:GetAttribute(name)
			if fighting() and type(lamps) == "string" and lamps ~= "" then
				push(cue)
			end
		end)
	end
	local lastCarry = 0
	local takes = 0
	player:GetAttributeChangedSignal("BossCarry"):Connect(function()
		local value = player:GetAttribute("BossCarry")
		local carry = if type(value) == "number" then value else 0
		if carry > lastCarry and fighting() then
			takes += 1
			local owner = packOwner()
			push({
				Id = `ST_BOSS_TAKE_{takes}`,
				Voice = StoryDefs.Boss.TakeVoice[owner],
				Priority = 3,
				Urgent = true,
				Lines = { { En = string.gsub(StoryDefs.Boss.Take, "{name}", owner), Vi = "", Seconds = 2.6 } },
			})
		end
		lastCarry = carry
	end)
end

-- Hết đêm ------------------------------------------------------------------------

local function onEnded()
	generation += 1
	caughtToken += 1 -- câu bị bắt đang chờ thì thôi
	table.clear(queue)
	show(subtitle, false)
	show(caughtLabel, false)
	closeCard()
	task.wait(0.2) -- Result, ResultReason ghi ngay sau Phase
	local won = nightState:GetAttribute("Result") == "Won"
	local reason = nightState:GetAttribute("ResultReason")
	if reason == "BossWin" then
		controllers.StoryScreen.Ending()
		return
	elseif reason == "BossLost" then
		return -- câu kết nằm ngay dưới tiêu đề của màn tổng kết (EndTransition)
	end
	task.wait(3) -- màn tổng kết tối hẳn rồi mới hiện chữ
	gui.DisplayOrder = LOOK.EndOrder
	subtitleFrame.Position = UDim2.fromScale(0.5, LOOK.Subtitle.EndY)
	subtitleFrame.Size = UDim2.fromOffset(LOOK.Subtitle.Width, LOOK.Subtitle.Size + 24)
	subtitle.TextYAlignment = Enum.TextYAlignment.Center
	subtitleFrame.BackgroundColor3 = Color3.new(0, 0, 0)
	subtitleFrame.BackgroundTransparency = 0.15 -- màn thấp thì bảng tổng kết chạy tới đây: có nền cho dễ đọc
	local defs = StoryDefs.NightEnd
	if not won then
		playSound(defs.Lost.Voice)
		setSubtitle(nil, defs.Lost.En, false)
		return
	end
	local line: { Speaker: string, Voice: string, En: string, Vi: string } = defs.AllBack
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("State") == "Dead" then
			line = defs.SomeLost
		end
	end
	if hasSound(line.Voice) then
		playSound(line.Voice)
	else
		speak(line.Speaker, line.En)
	end
	setSubtitle(line.Speaker, line.En, false)
	local question = defs.Question[nightNumber()]
	if question then
		task.wait(5)
		show(subtitle, false, 0.5)
		task.wait(0.8)
		playSound(question.Voice)
		setSubtitle(nil, question.En, false)
	end
end

function Story.Init(c: { [string]: any })
	controllers = c
	build()
end

function Story.Start()
	if not STORY.Enabled then
		return
	end
	nightState = ReplicatedStorage:WaitForChild("NightState")
	gui.Parent = player:WaitForChild("PlayerGui")
	rescale()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
	end

	local voices: { string } = {}
	collectVoices(StoryDefs, voices)
	controllers.Audio.Preload(voices)

	lastClock = clockNow()
	nightState:GetAttributeChangedSignal("Clock"):Connect(onClock)
	nightState:GetAttributeChangedSignal("RollCallBy"):Connect(function()
		if nightState:GetAttribute("RollCallBy") ~= nil then
			dropEchoes()
		end
	end)
	nightState:GetAttributeChangedSignal("RollCallDoneAt"):Connect(onRollCallDone)
	nightState:GetAttributeChangedSignal("Assemble"):Connect(function()
		if nightState:GetAttribute("Assemble") ~= nil then
			dropEchoes()
			push(StoryDefs.Assemble)
		end
	end)
	local wasChased = isChased()
	player:GetAttributeChangedSignal("ChasedBy"):Connect(function()
		local chased = isChased()
		if wasChased and not chased then
			chaseEndedAt = os.clock()
		end
		wasChased = chased
	end)
	Net.OnClient("Fx", onFx)
	for _, node in CollectionService:GetTagged("TaskNode") do
		watchNode(node)
	end
	CollectionService:GetInstanceAddedSignal("TaskNode"):Connect(watchNode)
	task.spawn(function()
		watchBoss(ReplicatedStorage:WaitForChild("BossState"))
	end)
	task.spawn(runQueue)

	local function onPhase()
		if phaseIs("Night") then
			task.spawn(onNight)
		elseif phaseIs("Ended") then
			task.spawn(onEnded)
		end
	end
	nightState:GetAttributeChangedSignal("Phase"):Connect(onPhase)
	onPhase()
end

return Story
