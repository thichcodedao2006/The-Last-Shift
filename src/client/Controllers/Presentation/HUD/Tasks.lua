--!strict
-- Controllers/Presentation/HUD/Tasks (cụm K7 Trình bày, phía client)
-- Phần 4 · Bảng task (mép phải, nhích lên trên giữa; đóng/mở được)
--   Không có khung nền: chữ trắng có viền và bóng đổ, phía sau là một lớp tối mềm loang từ mép phải (không thấy mép),
--   đủ để chữ đọc được ở chỗ sáng. Tay cầm là một viên nhỏ bo tròn (mũi tên + J), mép trên ngang dòng task đầu,
--   mờ bớt khi rảnh. Chữ đơn cách (Roboto Mono), tên task mới hiện từng chữ.
--   Luôn hiện tối đa 3 task (cả khi tự hé lẫn khi bấm J mở), còn lại gom thành dòng mờ "+N việc khác".
--   Thứ tự: task đang làm dở lên đầu, rồi task chính, rồi task phụ, cùng nhóm thì theo thứ tự giao.
--   Mỗi dòng: tên task kèm toà ("Khoá vòi · Nhà vệ sinh 37"), task phụ có nhãn nhỏ "phụ";
--   bên phải là bước hiện tại và số vật của bước đó ("B2/3 · 1/2"), đổi thì nảy một nhịp.
--   Đóng/mở bằng tab mũi tên hoặc phím J (Input action "TaskList"). Nhận task mới hoặc xong task thì bảng tự hé rồi đóng;
--   người chơi đã tự mở thì không tự đóng.
--   Xong task: vệt sáng quét qua dòng, tên chuyển xanh, giữ một nhịp rồi mờ đi và biến khỏi danh sách;
--   các dòng dưới trượt lên. Lúc đó hiện "Tối thiểu x/y" dưới bảng; đạt đủ thì báo "Đã đủ tối thiểu" một lần.
--   Đọc ReplicatedStorage.NightState.Tasks (đề xuất cho TaskService của K4): mỗi task một con, tên con là mã task,
--   Attribute Title, Building, Main, Order, Step, StepMax, Count, CountMax, Done. Tên toà tra Defs.Buildings.
--   TasksMin đọc trên NightState. TaskService (K4) hiện vẫn là stub nên LOOK.Demo = true: chạy dữ liệu giả ngay trên client.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Defs = require(ReplicatedStorage.Shared.Defs)
local Util = require(script.Parent.Util)

local corner = Util.corner
local plainFrame = Util.plainFrame
local tween = Util.tween
local approach = Util.approach

local Tasks = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080 trong Figma), không phải số cân bằng game
local LOOK = {
	ArrowImage = "rbxassetid://111006192992930", -- mũi tên ‹ trắng 32×32; mở bảng thì xoay thành ›
	-- Ghim góc trên phải của bảng vào giữa mép phải, rồi nhích lên 150 px để bảng nằm trên đường giữa một chút
	AnchorPoint = Vector2.new(1, 0),
	ScreenPoint = Vector2.new(1, 0.5),
	Offset = Vector2.new(0, -300),
	MinScale = 0.5,
	MaxRows = 3, -- số task hiện cùng lúc; còn lại ghi "+N việc khác"
	RowWidth = 410, -- đủ cho tên task + tên toà
	RowHeight = 46,
	PanelPadX = 12, -- lề chữ trong cột danh sách
	PanelPadY = 12, -- lề trên/dưới của danh sách
	-- Lớp tối mềm sau chữ: đậm nhất ở mép phải màn hình, nhạt dần về 0 khi vào trong; trên dưới cũng mờ dần
	Scrim = {
		Strength = 0.4, -- độ tối sát mép phải (0 = tắt hẳn)
		Fade = 160, -- loang thêm bao xa về bên trái so với cột chữ
		PadY = 40, -- loang thêm phía trên và dưới
	},
	EdgeGap = 12, -- khoảng hở giữa bảng và mép phải khi mở
	TabGap = 8, -- khoảng giữa tay cầm và cột chữ
	Tab = {
		W = 40,
		H = 80,
		Corner = 12,
		BgTransparency = 0.5, -- viên nền nhỏ chỉ quanh mũi tên và J
		ArrowSize = 22,
		ArrowY = -17, -- mũi tên nằm trên tâm viên bao nhiêu px
		Key = "J", -- chỉ là chữ nhắc; phím thật đặt trong Controllers/Player/Input
		KeySize = 30,
		KeyTextSize = 19,
		KeyY = 17, -- ô phím J nằm dưới tâm viên
		TopY = 0, -- mép trên viên so với mép trên dòng task đầu (âm là nhích lên, dương là hạ xuống)
		IdleTransparency = 0.2, -- mũi tên và J hơi mờ; rê chuột vào thì sáng và to lên
		IdleFade = 0.5, -- bảng đóng và không có gì mới thì cả viên mờ thêm chừng này
		HoverScale = 1.12,
	},
	Font = Enum.Font.GothamBold, -- chữ J và số
	NameFont = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold), -- kiểu chữ sổ ghi chép, có dấu tiếng Việt
	TypeCharsPerSecond = 45, -- tên task mới hiện từng chữ
	CountFont = Enum.Font.GothamMedium,
	TextSize = 22,
	CountSize = 19,
	CountWidth = 92, -- chỗ cho "B2/3 · 1/2"
	BuildingSize = 15, -- tên toà nhỏ hơn tên task
	BuildingTransparency = 0.45,
	MinorTag = "(Phụ)", -- nhãn nhỏ trước tên task phụ
	MinorTransparency = 0.35,
	MoreTextSize = 15, -- dòng "+N việc khác"
	MoreHeight = 22,
	TextColor = Color3.fromRGB(255, 255, 255),
	CountTransparency = 0.25,
	TextStrokeTransparency = 0.3, -- viền đen quanh chữ (đậm hơn vì không còn nền)
	Shadow = { Offset = Vector2.new(1, 2), Transparency = 0.35 }, -- bóng đổ dưới tên task
	DoneColor = Color3.fromRGB(150, 255, 170), -- màu tên task khi xong
	CounterTextSize = 16,
	CounterHeight = 22,
	MinReachedColor = Color3.fromRGB(150, 255, 170),
	SlideSpeed = 10, -- tốc độ trượt mở/đóng
	PeekSeconds = 3.5, -- tự hé bao lâu
	MoveSeconds = 0.35, -- dòng trượt lên, nền co giãn
	NewOffsetX = 30, -- dòng mới trượt vào từ bên phải bao xa
	SweepSeconds = 0.5, -- vệt sáng quét qua dòng khi xong
	DoneSeconds = 0.55, -- vệt sáng quét qua và tên đổi màu
	HoldSeconds = 0.7, -- giữ dòng đã xong (màu xanh) trước khi biến mất
	OutSeconds = 0.4, -- mờ đi và trượt sang phải
	OutOffsetX = 40,
	CountBump = 1.25,
	Demo = false, -- true: chạy dữ liệu giả ngay trên client; false: đọc NightState.Tasks (khi TaskService của K4 đã ghi)
}

-- Task
type TaskInfo = {
	id: string,
	title: string,
	building: string,
	main: boolean,
	order: number,
	done: boolean,
	step: number,
	stepMax: number,
	count: number,
	countMax: number,
	doneAt: number,
}
type TaskRow = {
	id: string,
	frame: Frame,
	sweep: Frame,
	sweepGradient: UIGradient,
	name: TextLabel,
	nameShadow: TextLabel,
	count: TextLabel,
	countScale: UIScale,
	busyUntil: number,
	typeStart: number,
}
local nightState: Instance? = nil
local taskRoot: Frame
local taskSlider: Frame
local taskPanel: Frame
local taskTab: TextButton
local tabFade = 0 -- 0 = rõ, 1 = mờ hẳn
local taskKey: TextLabel
local taskTabScale: UIScale
local taskArrow: ImageLabel
local taskCounter: TextLabel
local taskCounterScale: UIScale
local taskMore: TextLabel
local taskScrim: CanvasGroup? = nil
local taskInfo: { [string]: TaskInfo } = {}
local taskRows: { [string]: TaskRow } = {}
local taskSource: Instance? = nil
local taskDirty = false
local taskSynced = false
local tabHover = false
local manualOpen = false
local peekUntil = 0
local openAmount = 0
local counterUntil = 0
local minReachedShown = false

local function taskAreaSize(): Vector2
	local look = LOOK
	local width = look.Tab.W + look.TabGap + look.RowWidth + look.EdgeGap
	local height = look.MaxRows * look.RowHeight + 2 * look.PanelPadY + look.MoreHeight + look.CounterHeight + 8
	return Vector2.new(width, height)
end
local function taskListX(): number
	return LOOK.Tab.W + LOOK.TabGap
end
local function taskClosedShift(): number
	-- Đóng: đẩy cả bảng ra ngoài mép phải, chỉ còn tab
	local look = LOOK
	return look.TabGap + look.RowWidth + look.EdgeGap
end

-- Chiều cao phần dòng khi bảng đóng (3 dòng)
local function taskPanelHeight(): number
	local look = LOOK
	return look.MaxRows * look.RowHeight + 2 * look.PanelPadY
end

local function build(ctx: Util.Context)
	local look = LOOK
	local area = taskAreaSize()

	taskRoot = plainFrame("Tasks", area, Vector2.zero, ctx.gui)
	taskRoot.AnchorPoint = look.AnchorPoint
	taskRoot.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	taskRoot.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = taskRoot
	ctx.addScaled({ frame = taskRoot, scale = scale, screenPoint = look.ScreenPoint, offset = look.Offset, minScale = look.MinScale })

	taskSlider = plainFrame("Slider", area, Vector2.new(taskClosedShift(), 0), taskRoot)

	local tab = look.Tab
	local listX = taskListX()

	-- Lớp tối mềm: gradient ngang (đậm về mép phải) lồng trong CanvasGroup có gradient dọc (mờ trên dưới)
	local scrim = look.Scrim
	if scrim.Strength > 0 then
		local panelH = taskPanelHeight()
		local group = Instance.new("CanvasGroup")
		group.Name = "Scrim"
		group.BackgroundTransparency = 1
		group.Position = UDim2.fromOffset(listX - scrim.Fade, -scrim.PadY)
		group.Size = UDim2.fromOffset(scrim.Fade + look.RowWidth + look.EdgeGap + 40, panelH + 2 * scrim.PadY)
		group.ZIndex = 1
		group.Parent = taskSlider
		taskScrim = group
		local vertical = Instance.new("UIGradient")
		vertical.Rotation = 90
		vertical.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.3, 0),
			NumberSequenceKeypoint.new(0.7, 0),
			NumberSequenceKeypoint.new(1, 1),
		})
		vertical.Parent = group
		local shade = Instance.new("Frame")
		shade.BackgroundColor3 = Color3.new(0, 0, 0)
		shade.BorderSizePixel = 0
		shade.Size = UDim2.fromScale(1, 1)
		shade.Parent = group
		local horizontal = Instance.new("UIGradient")
		horizontal.Transparency = NumberSequence.new(1, 1 - scrim.Strength)
		horizontal.Parent = shade
	end

	-- Khung chứa các dòng; cắt theo chiều cao để dòng gọn theo khi bảng co lại
	taskPanel = plainFrame("Rows", Vector2.new(look.RowWidth, look.MaxRows * look.RowHeight), Vector2.new(listX, look.PanelPadY), taskSlider)
	taskPanel.ClipsDescendants = true
	taskPanel.ZIndex = 2

	-- Tay cầm: viên nhỏ bo tròn, mép trên ngang mép trên dòng task đầu tiên
	taskTab = Instance.new("TextButton")
	taskTab.Name = "Tab"
	taskTab.Text = ""
	taskTab.AutoButtonColor = false
	taskTab.Size = UDim2.fromOffset(tab.W, tab.H)
	taskTab.Position = UDim2.fromOffset(0, look.PanelPadY + tab.TopY)
	taskTab.BackgroundColor3 = Color3.new(0, 0, 0)
	taskTab.BackgroundTransparency = tab.BgTransparency
	taskTab.BorderSizePixel = 0
	taskTab.ZIndex = 2
	taskTab.Parent = taskSlider
	corner(taskTab, tab.Corner)
	local content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Size = UDim2.fromScale(1, 1)
	content.Parent = taskTab
	taskTabScale = Instance.new("UIScale")
	taskTabScale.Parent = content

	taskArrow = Instance.new("ImageLabel")
	taskArrow.Name = "Arrow"
	taskArrow.Image = look.ArrowImage
	taskArrow.BackgroundTransparency = 1
	taskArrow.ImageTransparency = tab.IdleTransparency
	taskArrow.AnchorPoint = Vector2.new(0.5, 0.5)
	taskArrow.Size = UDim2.fromOffset(tab.ArrowSize, tab.ArrowSize)
	taskArrow.Position = UDim2.new(0.5, 0, 0.5, tab.ArrowY)
	taskArrow.Parent = content

	taskKey = Instance.new("TextLabel")
	taskKey.Name = "Key"
	taskKey.Text = tab.Key
	taskKey.Font = look.Font
	taskKey.TextSize = tab.KeyTextSize
	taskKey.TextColor3 = look.TextColor
	taskKey.TextTransparency = tab.IdleTransparency
	taskKey.BackgroundTransparency = 1
	taskKey.AnchorPoint = Vector2.new(0.5, 0.5)
	taskKey.Size = UDim2.fromOffset(tab.KeySize, tab.KeySize)
	taskKey.Position = UDim2.new(0.5, 0, 0.5, tab.KeyY)
	taskKey.Parent = content
	corner(taskKey, 4)
	local keyBorder = Instance.new("UIStroke")
	keyBorder.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	keyBorder.Color = look.TextColor
	keyBorder.Transparency = 0.45
	keyBorder.Thickness = 1.5
	keyBorder.Parent = taskKey

	-- Dòng "Tối thiểu x/y" dưới bảng, chỉ hiện lúc xong task
	taskCounter = Instance.new("TextLabel")
	taskCounter.Name = "Counter"
	taskCounter.BackgroundTransparency = 1
	taskCounter.Font = look.CountFont
	taskCounter.TextSize = look.CounterTextSize
	taskCounter.TextColor3 = look.TextColor
	taskCounter.TextStrokeTransparency = look.TextStrokeTransparency
	taskCounter.TextXAlignment = Enum.TextXAlignment.Left
	taskCounter.Size = UDim2.fromOffset(look.RowWidth, look.CounterHeight)
	taskCounter.Position = UDim2.fromOffset(taskListX() + look.PanelPadX, look.PanelPadY + look.MaxRows * look.RowHeight + 4)
	taskCounter.Visible = false
	taskCounter.Parent = taskSlider
	taskCounterScale = Instance.new("UIScale")
	taskCounterScale.Parent = taskCounter

	-- Dòng "+N việc khác" khi bảng chỉ hiện 3 dòng
	taskMore = Instance.new("TextLabel")
	taskMore.Name = "More"
	taskMore.BackgroundTransparency = 1
	taskMore.FontFace = look.NameFont
	taskMore.TextSize = look.MoreTextSize
	taskMore.TextColor3 = look.TextColor
	taskMore.TextTransparency = 0.45
	taskMore.TextStrokeTransparency = look.TextStrokeTransparency
	taskMore.TextXAlignment = Enum.TextXAlignment.Left
	taskMore.Size = UDim2.fromOffset(look.RowWidth, look.MoreHeight)
	taskMore.Position = UDim2.fromOffset(listX + look.PanelPadX, look.PanelPadY + look.MaxRows * look.RowHeight)
	taskMore.Visible = false
	taskMore.ZIndex = 2
	taskMore.Parent = taskSlider
end

local function makeTaskRow(id: string, y: number): TaskRow
	local look = LOOK
	local frame = plainFrame("Task_" .. id, Vector2.new(look.RowWidth, look.RowHeight), Vector2.new(0, y), taskPanel)
	frame.ClipsDescendants = true

	-- Vệt sáng quét ngang khi xong task
	local sweep = plainFrame("Sweep", Vector2.new(look.RowWidth, look.RowHeight), Vector2.zero, frame)
	sweep.BackgroundTransparency = 0
	sweep.BackgroundColor3 = look.DoneColor
	sweep.Visible = false
	sweep.ZIndex = 2
	local sweepGradient = Instance.new("UIGradient")
	sweepGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.7),
		NumberSequenceKeypoint.new(1, 1),
	})
	sweepGradient.Offset = Vector2.new(-1, 0)
	sweepGradient.Parent = sweep

	local name = Instance.new("TextLabel")
	name.Name = "TaskName"
	name.BackgroundTransparency = 1
	name.FontFace = look.NameFont
	name.TextSize = look.TextSize
	name.TextColor3 = look.TextColor
	name.TextStrokeTransparency = look.TextStrokeTransparency
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.TextTruncate = Enum.TextTruncate.AtEnd
	name.RichText = true -- tên toà và nhãn "phụ" nhỏ, nhạt hơn tên task
	name.Position = UDim2.fromOffset(look.PanelPadX, 0)
	name.ZIndex = 3
	name.Parent = frame

	-- Bóng đổ: bản sao chữ màu đen lệch xuống, đồng bộ với tên mỗi khung hình
	local nameShadow = name:Clone()
	nameShadow.Name = "TaskNameShadow"
	nameShadow.TextColor3 = Color3.new(0, 0, 0)
	nameShadow.TextStrokeTransparency = 1
	nameShadow.Position = UDim2.fromOffset(look.PanelPadX + look.Shadow.Offset.X, look.Shadow.Offset.Y)
	nameShadow.ZIndex = 2
	nameShadow.Parent = frame

	local count = Instance.new("TextLabel")
	count.Name = "Count"
	count.BackgroundTransparency = 1
	count.Font = look.CountFont
	count.TextSize = look.CountSize
	count.TextColor3 = look.TextColor
	count.TextTransparency = look.CountTransparency
	count.TextStrokeTransparency = look.TextStrokeTransparency
	count.TextXAlignment = Enum.TextXAlignment.Right
	count.AnchorPoint = Vector2.new(1, 0)
	count.Size = UDim2.fromOffset(look.CountWidth, look.RowHeight)
	count.Position = UDim2.fromOffset(look.RowWidth - look.PanelPadX, 0)
	count.ZIndex = 3
	count.Parent = frame
	local countScale = Instance.new("UIScale")
	countScale.Parent = count

	return {
		id = id,
		frame = frame,
		sweep = sweep,
		sweepGradient = sweepGradient,
		name = name,
		nameShadow = nameShadow,
		count = count,
		countScale = countScale,
		busyUntil = 0,
		typeStart = 0,
	}
end

local function escape(text: string): string
	return (string.gsub(string.gsub(string.gsub(text, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"))
end

-- "B2/3 · 1/2": bước hiện tại / số bước, vật đã làm / cần làm ở bước đó. Chỉ có một bước thì chỉ ghi số vật
local function progressText(info: TaskInfo): string
	local items = if info.countMax > 1 then string.format("%d/%d", math.min(info.count, info.countMax), info.countMax) else ""
	if info.stepMax > 1 then
		local step = string.format("B%d/%d", math.min(info.step, info.stepMax), info.stepMax)
		return if items ~= "" then step .. " · " .. items else step
	end
	return items
end

-- Ghi chữ vào dòng: [phụ] Tên task · Toà, bên phải là tiến độ
local function fillTaskRow(row: TaskRow, info: TaskInfo)
	local look = LOOK
	local progress = progressText(info)
	local hasCount = progress ~= ""
	local nameWidth = look.RowWidth - 2 * look.PanelPadX - (if hasCount then look.CountWidth + 6 else 0)
	local minor = if info.main
		then ""
		else string.format('<font size="%d" transparency="%.2f">%s </font>', look.BuildingSize, look.MinorTransparency, look.MinorTag)
	local building = if info.building ~= ""
		then string.format(
			'<font size="%d" transparency="%.2f"> · %s</font>',
			look.BuildingSize,
			look.BuildingTransparency,
			escape(info.building)
		)
		else ""
	row.name.Text = minor .. escape(info.title) .. building
	row.name.Size = UDim2.fromOffset(nameWidth, look.RowHeight)
	row.count.Visible = hasCount
	row.count.Text = progress
end

-- Đặt độ trong suốt cho chữ của dòng (0 = rõ, 1 = ẩn)
local function setRowFade(row: TaskRow, fade: number, seconds: number)
	local look = LOOK
	local function mix(base: number): number
		return base + (1 - base) * fade
	end
	tween(row.name, seconds, { TextTransparency = mix(0), TextStrokeTransparency = mix(look.TextStrokeTransparency) })
	tween(row.count, seconds, { TextTransparency = mix(look.CountTransparency), TextStrokeTransparency = mix(look.TextStrokeTransparency) })
end

-- Xong task: vệt sáng quét qua, tên chuyển xanh
local function playComplete(row: TaskRow)
	local look = LOOK
	row.sweep.Visible = true
	row.sweepGradient.Offset = Vector2.new(-1, 0)
	tween(row.sweepGradient, look.SweepSeconds, { Offset = Vector2.new(1, 0) }, 0, Enum.EasingStyle.Sine).Completed:Connect(function()
		row.sweep.Visible = false
	end)
	tween(row.name, 0.25, { TextColor3 = look.DoneColor })
	tween(row.count, 0.25, { TextColor3 = look.DoneColor })
end

local function peek(now: number, seconds: number)
	peekUntil = math.max(peekUntil, now + seconds)
end

local function toggleTasks()
	if manualOpen or os.clock() < peekUntil then
		-- Đang tự hé mà bấm thì giữ mở luôn; đang mở tay thì đóng
		if manualOpen then
			manualOpen = false
			peekUntil = 0
		else
			manualOpen = true
		end
	else
		manualOpen = true
	end
end

local function number(value: any, default: number): number
	return if type(value) == "number" then value else default
end

-- Đọc folder task thành bảng TaskInfo
local function readTasks(source: Instance, now: number): { [string]: TaskInfo }
	local result: { [string]: TaskInfo } = {}
	for _, child in source:GetChildren() do
		local id = child.Name
		local title = child:GetAttribute("Title")
		if type(title) ~= "string" or title == "" then
			local def = (Defs.Tasks :: any)[id]
			title = if def and type(def.Name) == "string" then def.Name else id
		end
		local code = child:GetAttribute("Building")
		local building = ""
		if type(code) == "string" and code ~= "" then
			building = (Defs.Buildings :: any)[code] or ("Toà " .. code)
		end
		local old = taskInfo[id]
		local done = child:GetAttribute("Done") == true
		result[id] = {
			id = id,
			title = title :: string,
			building = building,
			main = child:GetAttribute("Main") ~= false, -- thiếu thì coi là task chính
			order = number(child:GetAttribute("Order"), math.huge),
			done = done,
			step = number(child:GetAttribute("Step"), 1),
			stepMax = number(child:GetAttribute("StepMax"), 1),
			count = number(child:GetAttribute("Count"), 0),
			countMax = number(child:GetAttribute("CountMax"), 1),
			doneAt = if old and old.done then old.doneAt elseif done then now else 0,
		}
	end
	return result
end

local function doneCount(): number
	local n = 0
	for _, info in taskInfo do
		if info.done then
			n += 1
		end
	end
	return n
end

local function tasksMin(): number
	local value = if nightState then nightState:GetAttribute("TasksMin") else nil
	if LOOK.Demo and taskSource then
		value = taskSource:GetAttribute("TasksMin")
	end
	return if type(value) == "number" and value > 0 then value else 3
end

-- Xếp dòng: chỉ task chưa xong; dòng đang chạy hiệu ứng xong vẫn giữ chỗ tới khi hết.
-- Đang làm dở lên đầu, rồi task chính, rồi task phụ, cùng nhóm theo thứ tự giao
local function layoutTasks(now: number)
	local look = LOOK
	local pending: { TaskInfo } = {}
	for id, info in taskInfo do
		local row = taskRows[id]
		if not info.done or (row and row.busyUntil > now) then
			table.insert(pending, info)
		end
	end
	local function rank(info: TaskInfo): number
		local started = info.step > 1 or info.count > 0
		return if started then 0 elseif info.main then 1 else 2
	end
	table.sort(pending, function(a, b)
		local ra, rb = rank(a), rank(b)
		if ra ~= rb then
			return ra < rb
		end
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.id < b.id
	end)

	local limit = look.MaxRows

	local keep: { [string]: boolean } = {}
	local shown = 0
	for _, info in pending do
		if shown >= limit then
			break
		end
		shown += 1
		keep[info.id] = true
		local y = (shown - 1) * look.RowHeight
		local row = taskRows[info.id]
		if row == nil then
			-- Dòng mới trượt vào từ phải và hiện dần
			local newRow = makeTaskRow(info.id, y)
			newRow.frame.Position = UDim2.fromOffset(look.NewOffsetX, y)
			fillTaskRow(newRow, info)
			newRow.name.TextTransparency = 1
			newRow.name.TextStrokeTransparency = 1
			newRow.count.TextTransparency = 1
			newRow.count.TextStrokeTransparency = 1
			setRowFade(newRow, 0, look.MoveSeconds)
			-- Tên hiện từng chữ như đang gõ
			newRow.name.MaxVisibleGraphemes = 0
			newRow.typeStart = os.clock()
			taskRows[info.id] = newRow
			row = newRow
		end
		local r = row :: TaskRow
		fillTaskRow(r, info)
		tween(r.frame, look.MoveSeconds, { Position = UDim2.fromOffset(0, y) })
	end

	-- Dòng không còn trong danh sách (đã xong, bị bỏ) thì mờ đi, trượt sang phải rồi xoá
	for id, row in taskRows do
		if not keep[id] then
			taskRows[id] = nil
			local frame = row.frame
			setRowFade(row, 1, look.OutSeconds)
			tween(frame, look.OutSeconds, { Position = UDim2.fromOffset(look.OutOffsetX, frame.Position.Y.Offset) }).Completed:Connect(function()
				frame:Destroy()
			end)
		end
	end

	-- "+N việc khác" ngay dưới dòng cuối, rồi tới dòng "Tối thiểu"
	local hidden = #pending - shown
	local bottom = look.PanelPadY + math.max(shown, 1) * look.RowHeight
	taskMore.Visible = hidden > 0
	taskMore.Text = string.format("+%d việc khác", hidden)
	tween(taskMore, look.MoveSeconds, { Position = UDim2.fromOffset(taskListX() + look.PanelPadX, bottom) })
	if hidden > 0 then
		bottom += look.MoreHeight
	end
	tween(taskCounter, look.MoveSeconds, { Position = UDim2.fromOffset(taskListX() + look.PanelPadX, bottom + 4) })

	-- Lớp tối mềm giãn theo chiều cao danh sách
	local scrim = taskScrim
	if scrim then
		local height = bottom + look.CounterHeight + 2 * look.Scrim.PadY
		tween(scrim, look.MoveSeconds, { Size = UDim2.fromOffset(scrim.Size.X.Offset, height) })
	end
end

local function showCounter(now: number, revealAt: number)
	local look = LOOK
	if minReachedShown then
		return
	end
	local after = doneCount()
	local need = tasksMin()
	counterUntil = peekUntil
	taskCounter.Text = string.format("Tối thiểu %d/%d", math.max(0, after - 1), need)
	taskCounter.TextColor3 = look.TextColor
	-- Số cũ trước, dòng đổi màu xong thì nhảy sang số mới
	task.delay(revealAt - now, function()
		if after >= need then
			minReachedShown = true
			taskCounter.Text = "Đã đủ tối thiểu"
			taskCounter.TextColor3 = look.MinReachedColor
		else
			taskCounter.Text = string.format("Tối thiểu %d/%d", after, need)
		end
		taskCounterScale.Scale = look.CountBump
		tween(taskCounterScale, 0.3, { Scale = 1 }, 0, Enum.EasingStyle.Back)
	end)
end

local function syncTasks(now: number)
	taskDirty = false
	local source = taskSource
	if source == nil then
		return
	end
	local look = LOOK
	local fresh = readTasks(source, now)
	local firstSync = not taskSynced
	taskSynced = true

	local added = false
	local completed: { string } = {}
	for id, info in fresh do
		local old = taskInfo[id]
		if old == nil then
			added = true
		elseif info.done and not old.done then
			table.insert(completed, id)
		elseif info.count > old.count or info.step > old.step then
			local row = taskRows[id]
			if row then
				row.countScale.Scale = look.CountBump
				tween(row.countScale, 0.3, { Scale = 1 }, 0, Enum.EasingStyle.Back)
			end
		end
	end
	taskInfo = fresh
	if next(taskInfo) == nil then
		minReachedShown = false -- đêm mới / dữ liệu giả chạy lại
	end

	local animTotal = look.DoneSeconds + look.HoldSeconds
	for _, id in completed do
		local row = taskRows[id]
		if row then
			row.busyUntil = now + animTotal
			playComplete(row)
			-- Hết hiệu ứng thì xếp lại: dòng mờ đi biến mất, dòng dưới trượt lên
			task.delay(animTotal, function()
				taskDirty = true
			end)
		end
	end
	if #completed > 0 then
		peek(now, animTotal + look.OutSeconds + look.PeekSeconds * 0.5)
		showCounter(now, now + look.DoneSeconds)
	elseif added or firstSync and next(taskInfo) ~= nil then
		peek(now, look.PeekSeconds)
	end

	layoutTasks(now)
end

local function watchTaskSource(source: Instance)
	taskSource = source
	local function watchChild(child: Instance)
		child.AttributeChanged:Connect(function()
			taskDirty = true
		end)
	end
	for _, child in source:GetChildren() do
		watchChild(child)
	end
	source.ChildAdded:Connect(function(child)
		watchChild(child)
		taskDirty = true
	end)
	source.ChildRemoved:Connect(function()
		taskDirty = true
	end)
	taskDirty = true
end

-- Dữ liệu giả trên client (LOOK.Demo): 7 task Đêm 1, làm dần từng bước, xong vài task rồi lặp lại
local function runTaskDemo()
	local folder = Instance.new("Folder")
	folder.Name = "TasksDemo"
	folder:SetAttribute("TasksMin", 4)
	watchTaskSource(folder)
	local list = { -- mẫu, toà
		{ "ThuChiaXe", "44" },
		{ "KhoaVoi", "37" },
		{ "DonLop", "02" },
		{ "TatDenPha", "43" },
		{ "DongKhoi", "01" },
		{ "CatHoSo", "07" },
		{ "TatLoa", "12" },
	}
	local function add(i: number, template: string, building: string): Configuration
		local def = (Defs.TaskTemplates :: any)[template]
		local t = Instance.new("Configuration")
		t.Name = string.format("N1-%02d", i)
		t:SetAttribute("Title", def.Title)
		t:SetAttribute("Building", building)
		t:SetAttribute("Main", def.Main)
		t:SetAttribute("Order", i)
		t:SetAttribute("Step", 1)
		t:SetAttribute("StepMax", #def.Steps)
		t:SetAttribute("Count", 0)
		t:SetAttribute("CountMax", def.Steps[1])
		t:SetAttribute("Done", false)
		t.Parent = folder
		return t
	end
	-- Làm hết một task, từng vật một
	local function work(t: Configuration, template: string, delay: number)
		local steps = (Defs.TaskTemplates :: any)[template].Steps
		for step, max in steps do
			t:SetAttribute("Step", step)
			t:SetAttribute("CountMax", max)
			for count = 1, max do
				t:SetAttribute("Count", count)
				task.wait(delay)
			end
		end
		t:SetAttribute("Done", true)
	end
	task.spawn(function()
		while true do
			folder:ClearAllChildren()
			task.wait(2)
			local made = {}
			for i, entry in list do
				made[i] = add(i, entry[1], entry[2])
			end
			task.wait(4)
			work(made[2], "KhoaVoi", 1.2)
			task.wait(4)
			work(made[3], "DonLop", 0.8)
			task.wait(4)
			work(made[1], "ThuChiaXe", 1)
			task.wait(4)
			work(made[7], "TatLoa", 0.8)
			task.wait(8)
		end
	end)
end

local function render(dt: number, now: number)
	local look = LOOK
	if taskDirty then
		syncTasks(now)
	end
	taskRoot.Visible = next(taskInfo) ~= nil
	if not taskRoot.Visible then
		return
	end

	local open = manualOpen or now < peekUntil
	openAmount = approach(openAmount, if open then 1 else 0, look.SlideSpeed, dt)
	if math.abs(openAmount - (if open then 1 else 0)) < 0.002 then
		openAmount = if open then 1 else 0
	end
	taskSlider.Position = UDim2.fromOffset(taskClosedShift() * (1 - openAmount), 0)
	taskArrow.Rotation = 180 * openAmount
	-- Tay cầm: rê chuột thì sáng và to nhẹ; bảng đóng mà không có gì mới thì mờ bớt
	local tab = look.Tab
	local hover = if tabHover then 1 else 0
	taskTabScale.Scale = approach(taskTabScale.Scale, 1 + (tab.HoverScale - 1) * hover, 14, dt)
	tabFade = approach(tabFade, if tabHover or open then 0 else tab.IdleFade, 6, dt)
	local function faded(base: number): number
		return 1 - (1 - base) * (1 - tabFade)
	end
	taskTab.BackgroundTransparency = faded(tab.BgTransparency)
	local icon = faded(tab.IdleTransparency * (1 - hover))
	taskArrow.ImageTransparency = icon
	taskKey.TextTransparency = icon

	-- Tên task mới hiện dần từng chữ; bóng đổ chạy theo tên
	local shadowAlpha = 1 - look.Shadow.Transparency
	for _, row in taskRows do
		local shadow = row.nameShadow
		shadow.Text = row.name.Text
		shadow.Size = row.name.Size
		shadow.MaxVisibleGraphemes = row.name.MaxVisibleGraphemes
		shadow.TextTransparency = 1 - (1 - row.name.TextTransparency) * shadowAlpha
		if row.typeStart > 0 then
			local total = utf8.len(row.name.ContentText) or 0
			local typed = math.floor((now - row.typeStart) * look.TypeCharsPerSecond)
			if typed >= total then
				row.name.MaxVisibleGraphemes = -1
				row.typeStart = 0
			else
				row.name.MaxVisibleGraphemes = typed
			end
		end
	end

	taskCounter.Visible = now < counterUntil and openAmount > 0.5
end

function Tasks.Build(ctx: Util.Context)
	build(ctx)
end

function Tasks.Start(ctx: Util.Context)
	nightState = ctx.nightState

	-- Phím J (Input action "TaskList") và bấm vào tay cầm
	local input = ctx.controllers.Input
	if input then
		input.Pressed:Connect(function(action: string)
			if action == "TaskList" then
				toggleTasks()
			end
		end)
	end
	taskTab.Activated:Connect(toggleTasks)
	taskTab.MouseEnter:Connect(function()
		tabHover = true
	end)
	taskTab.MouseLeave:Connect(function()
		tabHover = false
	end)

	if LOOK.Demo then
		runTaskDemo()
	else
		local state = nightState :: Instance
		local existing = state:FindFirstChild("Tasks")
		if existing then
			watchTaskSource(existing)
		else
			local conn: RBXScriptConnection
			conn = state.ChildAdded:Connect(function(child)
				if child.Name == "Tasks" then
					conn:Disconnect()
					watchTaskSource(child)
				end
			end)
		end
	end
end

function Tasks.Render(dt: number, now: number)
	render(dt, now)
end

return Tasks
