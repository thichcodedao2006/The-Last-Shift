--!strict
-- Controllers/Presentation/Notebook (cụm K7 Trình bày, phía client)
-- Sổ giao ca: giao diện riêng (ScreenGui "Notebook"), thay cho bảng task bên phải và sổ nhiều trang trong HUD.
--   Luật mới: mỗi người chỉ cầm một việc, làm xong mới nhận việc tiếp. Sổ chỉ có MỘT trang, không lật:
--   tên việc (+ nhãn PHỤ), toà, checklist các bước (ô tích, số vật, dòng phòng), bước hiện tại có mũi tên đỏ và
--   gạch chân; bước xong có dấu tích và gạch ngang; việc làm theo thứ tự thì bước chưa tới mờ đi. Xong việc: dấu
--   ĐÃ XONG và dòng nhắc về bảng giao ca. Chưa nhận việc: trang ghi hướng dẫn ra bảng giao ca ở nhà bảo vệ 41.
--   Góc trên phải (cùng hàng SỔ GIAO CA): tiến độ cả đội "Đội: x/y việc" (TasksDone/TasksTotal).
--   Nút J ở giữa mép phải màn hình; có cập nhật thì nút nhích ra, hiện chấm cam và một dòng ngắn bên cạnh.
--   Phím: R (hoặc J) mở (Input "TaskList"), R/J đóng (context Notebook của Input, "NotebookClose"). Khi sổ mở, Input chặn Q/E.
--
-- Nguồn dữ liệu: ReplicatedStorage.NightState.Tasks/<mã> (Title, Building, Main, Order, Kind, Step, Done,
--   S<i>Text, S<i>Building, S<i>Rooms, S<i>Count, S<i>Max, S<i>Done) và NightState (TasksDone, TasksTotal).
--   Việc đang cầm: Attribute "ActiveTask" trên Player (mã task; "" là chưa nhận), do server Night/TaskClaim ghi (bản demo).
--   Khi server chưa ghi (Attribute không tồn tại) và LOOK.FallbackFirstOpen = true: tạm hiện việc chưa xong đầu
--   tiên (việc chính trước) để sổ không trống lúc thử.
-- Bản thử (không cần map/server), lệnh chat:
--   /so            việc kế tiếp trong 7 việc Đêm 1 (dựng từ Defs.Tasks + Defs.TaskTemplates, mọi bước về 0)
--   /so 3 | /so CatHoSo   chọn việc theo số thứ tự hoặc mã
--   /so buoc       thêm 1 vật cho bước đang làm (đủ thì xong bước)     /so xong   xong cả việc
--   /so trong      trang "chưa nhận việc"                              /so tat    thôi thử, đọc lại theo server
--   /so dong       bật vạch căn dòng; /so dong <dòng đầu> <khoảng cách> chỉnh thử FirstLine, LineGap
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")

local Defs = require(ReplicatedStorage.Shared.Defs)
local BuildingNames = require(script.Parent.HUD.BuildingNames) -- tên toà hiển thị (tiếng Anh)
local Util = require(script.Parent.HUD.Util)
local TaskCard = require(script.Parent.HUD.TaskCard) -- thẻ NEW TASK giữa màn hình rồi bay vào nút sổ

local corner = Util.corner
local plainFrame = Util.plainFrame
local tween = Util.tween

local Notebook = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080; toạ độ trong sổ = px Figma 2x ÷ 2)
local LOOK = {
	BookImage = "rbxassetid://76812271273786", -- nb_book_en 920×1280 (2x): giấy cũ sáng, dòng kẻ rõ, chữ in SHIFT LOG (18/12)
	IconImage = "rbxassetid://79129998953151", -- nb_icon trắng, nút J
	CheckImage = "rbxassetid://87061559041791", -- nb_check
	StampImage = "rbxassetid://129454188848291", -- nb_stamp_en 380×130: dấu đỏ "DONE"
	StrikeImage = "rbxassetid://82153100396412", -- nb_strike, kéo dãn ngang
	ArrowImage = "rbxassetid://95197904142819", -- nb_arrow
	UnderlineImage = "rbxassetid://135948204498140", -- nb_underline, kéo dãn ngang
	BoxImage = "rbxassetid://103462344356238", -- nb_box
	PinImage = "rbxassetid://107684919814650", -- nb_pin (đen).
	-- Sổ giữa màn hình
	Size = Vector2.new(460, 640),
	Rotation = 0, -- không xoay: chữ xoay bị răng cưa, khó đọc
	MinScale = 0.45,
	Scale = 1.25, -- 1080p: sổ cao khoảng 800 px
	OpenOffsetY = 40, -- sổ trượt lên bấy nhiêu px khi mở
	OpenSeconds = 0.22,
	-- Mốc trên trang (khớp ảnh nb_book)
	ContentX = 78,
	ContentRight = 414,
	FirstLine = 196, -- dòng kẻ đầu tiên
	StepMid = 11, -- giữa thân chữ bước cao hơn dòng kẻ bấy nhiêu px: ô tích, mũi tên căn theo đây
	TextDrop = 9, -- font viết tay có khoảng trống dưới chân chữ: hạ khung chữ xuống để nét chữ ngồi đúng dòng kẻ
	StepStartLine = 1, -- bước 1 ngồi trên dòng kẻ đầu tiên
	LineGap = 34,
	Title = { Y = 72, H = 50, Size = 42 },
	-- Nơi làm việc: chữ máy đánh chữ, IN HOA, mực đỏ nâu, khác hẳn chữ viết tay của các bước
	Building = {
		Y = 130,
		H = 30,
		Size = 17,
		Pin = Vector2.new(16, 20),
		Font = Font.new("rbxasset://fonts/families/SpecialElite.json"),
		Color = Color3.fromRGB(142, 42, 34),
		Upper = true,
	},
	StepSize = 26,
	StepNowSize = 29, -- bước đang làm: chữ to nhất trong checklist
	-- Dòng phòng dưới mỗi bước: là dòng PHỤ, luôn nhỏ hơn tên bước (khoảng 3/4). Bước đang làm (Now) nổi lên nhờ
	-- mực đỏ, ghim và không mờ, không nhờ cỡ chữ; dài thì xuống dòng thứ hai nếu trang còn chỗ (LastLine)
	Room = {
		Size = 19,
		NowSize = 22,
		Indent = 20, -- chừa chỗ cho ghim
		Pin = Vector2.new(14, 17),
		CharWidth = 0.42, -- bề rộng trung bình một ký tự viết tay, tính theo cỡ chữ
	},
	LastLine = 11, -- số dòng kẻ dùng được cho checklist (dưới đó là chân trang)
	CountSize = 18,
	StepTextX = 110,
	CountWidth = 56,
	Box = 24,
	Check = 32,
	Arrow = Vector2.new(30, 20),
	ArrowX = 28, -- nằm hẳn trong lề trái, trước vạch đỏ (x 62)
	Stamp = { X = 240, Y = 520, W = 190, H = 65, Rotation = -12 }, -- X 240: dấu nằm gọn trong trang (rộng 460)
	FooterY = 572,
	TeamY = 48, -- (cũ) "Team 2/5" từng nằm cùng hàng chữ SỔ GIAO CA; nay hàng đó là nút [R] Close, Team xuống FooterY
	Close = { W = 128, H = 32, TextSize = 18, Y = 30 }, -- nút [R] Close trong trang, góc trên phải (Nam 16/12)
	FooterSize = 16,
	Ink = Color3.fromRGB(43, 34, 25),
	RedInk = Color3.fromRGB(142, 42, 34),
	DoneTransparency = 0.45,
	LockedTransparency = 0.55,
	RoomTransparency = 0.1,
	HandFont = Font.new("rbxasset://fonts/families/PatrickHand.json"), -- nét viết tay; thiếu dấu thì đổi font
	PrintFont = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	-- Nút R giữa mép phải
	Button = { Size = Vector2.new(78, 52), Icon = Vector2.new(26, 30), Scale = 1.5 }, -- Scale: phóng cả nút J (1 = cỡ bản đầu)
	-- Nút R nhích lên nửa (cao nút M + khe) để cụm R + M (Minimap, ngay dưới) nằm giữa mép phải màn hình
	ButtonGroupShift = -(52 + 10) / 2,
	ButtonColor = Color3.fromRGB(18, 16, 14),
	BadgeColor = Color3.fromRGB(255, 170, 40),
	TextColor = Color3.fromRGB(241, 241, 238),
	PeekSeconds = 2.2,
	-- Nhận việc mới: thẻ NEW TASK (HUD/TaskCard) bay vào nút sổ, rồi dòng nhắc này hiện HintSeconds giây
	NewTaskHintPhone = "Shift Log  ·  Map", -- điện thoại không có phím
	NewTaskHint = '<font color="#FFAA28">[R]</font> Shift Log  ·  <font color="#FFAA28">[Tab]</font> Map',
	HintSeconds = 4,
	PulseColor = Color3.fromRGB(255, 170, 40), -- viền nút sổ nhấp nháy tới khi mở sổ
	BadgeRing = { Seconds = 1, Grow = 3.2 }, -- chấm cam: mỗi Seconds giây một vòng lan ra tới Grow lần cỡ chấm rồi tắt
	FallbackFirstOpen = true, -- server chưa ghi ActiveTask (chưa có TaskClaim) thì tạm hiện việc chưa xong đầu tiên
	Demo = true,
}

type StepInfo = { text: string, building: string, rooms: string, count: number, max: number, done: boolean }
type TaskInfo = {
	id: string,
	title: string,
	building: string,
	main: boolean,
	order: number,
	kind: string,
	step: number,
	done: boolean,
	steps: { StepInfo },
}

local player = Players.LocalPlayer
local gui: ScreenGui
local holder: Frame
local book: Frame
local closeButton: TextButton -- [R] Close cạnh trên phải sổ: bấm chuột cũng đóng (góp ý 11/12 #35)
local content: Frame
local button: TextButton
local buttonHolder: Frame
local badge: Frame
local peek: TextLabel
local buttonStroke: UIStroke
local badgeRing: Frame -- vòng lan ra từ chấm cam, mỗi giây một lần
local badgeRingStroke: UIStroke
local footerTeam: TextLabel
local guideLayer: Frame? = nil -- /so dong: vạch đỏ đánh dấu chỗ code đặt chữ, để căn với dòng kẻ trên ảnh
local input: any = nil
local cursor: any = nil
local nightState: Instance? = nil
local scaled: { Util.ScaledItem } = {}

local isOpen = false
local dirty = true
local lastSnapshot: { id: string, done: boolean, step: number, counts: { number }, doneSteps: { boolean } }? = nil
local peekUntil = 0
local stampShownFor = ""

local function number(value: any, default: number): number
	return if type(value) == "number" then value else default
end

local function text(value: any): string
	return if type(value) == "string" then value else ""
end

local function buildingName(code: string): string
	if code == "" then
		return ""
	end
	return BuildingNames.Get(code)
end

local function tasksFolder(): Instance?
	return nightState and nightState:FindFirstChild("Tasks")
end

local function readTask(row: Instance): TaskInfo
	local steps: { StepInfo } = {}
	local i = 1
	while row:GetAttribute(`S{i}Text`) ~= nil do
		table.insert(steps, {
			text = text(row:GetAttribute(`S{i}Text`)),
			building = text(row:GetAttribute(`S{i}Building`)),
			rooms = text(row:GetAttribute(`S{i}Rooms`)),
			count = number(row:GetAttribute(`S{i}Count`), 0),
			max = number(row:GetAttribute(`S{i}Max`), 1),
			done = row:GetAttribute(`S{i}Done`) == true,
		})
		i += 1
	end
	local title = text(row:GetAttribute("Title"))
	return {
		id = row.Name,
		title = if title ~= "" then title else row.Name,
		building = text(row:GetAttribute("Building")),
		main = row:GetAttribute("Main") ~= false,
		order = number(row:GetAttribute("Order"), 0),
		kind = text(row:GetAttribute("Kind")),
		step = number(row:GetAttribute("Step"), 1),
		done = row:GetAttribute("Done") == true,
		steps = steps,
	}
end

-- BẢN THỬ: dựng việc giả từ mẫu task Đêm 1 (Defs.Tasks + Defs.TaskTemplates) để thử sổ mà không cần map hay server.
-- Phòng và toà của từng bước là dữ liệu mẫu cho dễ nhìn; trong game lấy từ node trên map (S<i>Rooms, S<i>Building).
local DEMO_ROOMS: { [string]: { { rooms: string, building: string? } } } = {
	ThuChiaXe = { { rooms = "bike row, by the lamp post" }, { rooms = "key cabinet", building = "41" } },
	KhoaVoi = { { rooms = "Men's WC, Women's WC, washroom" } },
	DonLop = { { rooms = "Room 101, Room 102" }, { rooms = "Room 101, Room 102" }, { rooms = "Room 101, Room 102" } },
	TatDenPha = { { rooms = "north lamp post base" }, { rooms = "north lamp post base" } },
	DongKhoi = { { rooms = "floor 1, floor 2" }, { rooms = "floor 1 corridor" } },
	CatHoSo = { { rooms = "duty room door" }, { rooms = "Staff Room 1, Staff Room 2" }, { rooms = "archive shelf" } },
	TatLoa = { { rooms = "main door" }, { rooms = "lobby" }, { rooms = "backstage" }, { rooms = "control room" }, { rooms = "stage" } },
}
local demoMode = false
local demoTask: TaskInfo? = nil -- nil khi demoMode = chưa nhận việc
local demoKeys: { string } = {}

local function demoBuild(key: string): TaskInfo?
	local def = (Defs.Tasks :: any)[key]
	local template = (Defs.TaskTemplates :: any)[key]
	if def == nil then
		return nil
	end
	local rooms = DEMO_ROOMS[key] or {}
	local steps: { StepInfo } = {}
	for i, step in def.Steps do
		local need = if template and template.Steps and template.Steps[i] then template.Steps[i] else 1
		local info = rooms[i] or { rooms = "" }
		table.insert(steps, { text = step.Text, building = info.building or "", rooms = info.rooms, count = 0, max = need, done = false })
	end
	return {
		id = "demo_" .. key,
		title = if template and template.Title then template.Title else def.Name,
		building = if template and template.Buildings then template.Buildings[1] else "",
		main = def.Side ~= true,
		order = 1,
		kind = def.Kind,
		step = 1,
		done = false,
		steps = steps,
	}
end

-- Thêm một vật cho bước đang làm (chuỗi: bước hiện tại; tự do: bước chưa xong đầu tiên)
local function demoAdvance(t: TaskInfo)
	for _, s in t.steps do
		if not s.done then
			s.count += 1
			if s.count >= s.max then
				s.done = true
			end
			break
		end
	end
	t.step = #t.steps
	for i, s in t.steps do
		if not s.done then
			t.step = i
			break
		end
	end
	local all = true
	for _, s in t.steps do
		all = all and s.done
	end
	t.done = all
end

local function copyTask(t: TaskInfo): TaskInfo
	local steps: { StepInfo } = {}
	for i, s in t.steps do
		steps[i] = table.clone(s)
	end
	local c = table.clone(t)
	c.steps = steps
	return c
end

-- Việc đang cầm: Player.ActiveTask; chưa có Attribute thì tạm lấy việc chưa xong đầu tiên
local function activeTask(): TaskInfo?
	if demoMode then
		return if demoTask then copyTask(demoTask) else nil
	end
	local folder = tasksFolder()
	if folder == nil then
		return nil
	end
	local id: string? = nil
	do
		local attr = player:GetAttribute("ActiveTask")
		if typeof(attr) == "string" then
			id = attr
		end
	end
	if id ~= nil then
		local row = if id ~= "" then folder:FindFirstChild(id) else nil
		return if row then readTask(row) else nil
	end
	if not LOOK.FallbackFirstOpen then
		return nil
	end
	local best: TaskInfo? = nil
	for _, row in folder:GetChildren() do
		local t = readTask(row)
		if not t.done then
			local b = best
			if b == nil or (t.main and not b.main) or (t.main == b.main and t.order < b.order) then
				best = t
			end
		end
	end
	return best
end

local function newLabel(parent: Instance, props: { [string]: any }): TextLabel
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.FontFace = LOOK.HandFont
	t.TextColor3 = LOOK.Ink
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.TextYAlignment = Enum.TextYAlignment.Bottom
	t.TextTruncate = Enum.TextTruncate.AtEnd
	for k, v in props do
		(t :: any)[k] = v
	end
	t.Parent = parent
	return t
end

-- Chữ dài quá khung thì co nhỏ dần (tối đa maxSize, tối thiểu 60%), không bị cắt "…"
local function fit(label: TextLabel, maxSize: number): TextLabel
	label.TextScaled = true
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = maxSize
	c.MinTextSize = math.floor(maxSize * 0.6)
	c.Parent = label
	return label
end

local function newImage(parent: Instance, id: string, position: Vector2, size: Vector2): ImageLabel
	local img = Instance.new("ImageLabel")
	img.BackgroundTransparency = 1
	img.Image = id
	img.ScaleType = Enum.ScaleType.Fit
	img.Position = UDim2.fromOffset(position.X, position.Y)
	img.Size = UDim2.fromOffset(size.X, size.Y)
	img.Parent = parent
	return img
end

-- Gạch chân / gạch ngang dài theo chữ: TextBounds có thể chưa tính xong lúc vừa tạo nên cập nhật khi đổi
-- Bề rộng chữ theo px thiết kế: TextBounds tính theo px màn hình (đã nhân UIScale của sổ) nên chia lại
local function textWidth(label: TextLabel): number
	local design = label.Size.X.Offset
	local screen = label.AbsoluteSize.X
	local k = if design > 0 and screen > 0 then screen / design else 1
	return label.TextBounds.X / k
end

-- Chạy lại khi chữ hay tỉ lệ màn hình đổi
local function onTextResize(label: TextLabel, apply: () -> ())
	apply()
	label:GetPropertyChangedSignal("TextBounds"):Connect(apply)
	label:GetPropertyChangedSignal("AbsoluteSize"):Connect(apply)
end

local function followWidth(label: TextLabel, img: ImageLabel, extra: number, maxWidth: number)
	onTextResize(label, function()
		img.Size = UDim2.fromOffset(math.min(textWidth(label), maxWidth) + extra, img.Size.Y.Offset)
	end)
end

-- Vạch đỏ mảnh ở mọi dòng kẻ code dùng (FirstLine + k × LineGap), đậm hơn ở dòng bước bắt đầu
local function drawGuides(show: boolean)
	if guideLayer then
		guideLayer:Destroy()
		guideLayer = nil
	end
	if not show then
		return
	end
	local layer = plainFrame("Guides", LOOK.Size, Vector2.zero, content.Parent :: Instance)
	layer.ZIndex = 5
	guideLayer = layer
	for k = 0, 13 do
		local y = LOOK.FirstLine + k * LOOK.LineGap
		local bar = plainFrame("Line" .. k, Vector2.new(LOOK.ContentRight - 40, 1), Vector2.new(40, y), layer)
		bar.BackgroundTransparency = if k == LOOK.StepStartLine - 1 then 0 else 0.4
		bar.BackgroundColor3 = Color3.fromRGB(255, 0, 60)
		bar.ZIndex = 5
	end
end

-- Nơi làm của một bước: phòng; bước ở toà khác toà của việc thì ghi thêm tên toà
local function whereOf(t: TaskInfo, s: StepInfo): string
	if s.building ~= "" and s.building ~= t.building then
		return buildingName(s.building) .. (if s.rooms ~= "" then " · " .. s.rooms else "")
	end
	return s.rooms
end

local function renderPage()
	dirty = false
	content:ClearAllChildren()
	local look = LOOK
	local x, right = look.ContentX, look.ContentRight
	local width = right - x

	local team = nightState
	local doneCount = number(team and team:GetAttribute("TasksDone"), 0)
	local totalCount = number(team and team:GetAttribute("TasksTotal"), 0)
	if demoMode and totalCount == 0 then
		doneCount, totalCount = 2, 5 -- bản thử: số giả để xem chân trang
	end
	footerTeam.Text = if totalCount > 0 then string.format("Team: <b>%d/%d</b> tasks", doneCount, totalCount) else ""

	local t = activeTask()
	if t == nil then
		newLabel(content, {
			Name = "Empty",
			Text = "No task yet.\n\nGo to the <b>shift board</b> to take one.\n\nOne task each: finish it before taking another.",
			RichText = true,
			TextWrapped = true,
			TextTruncate = Enum.TextTruncate.None,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextSize = 34,
			Position = UDim2.fromOffset(x, look.Title.Y + 10),
			Size = UDim2.fromOffset(width, 300),
		})
		return
	end

	-- Tên việc, toà
	local title = newLabel(content, {
		Name = "Title",
		Text = t.title,
		TextSize = look.Title.Size,
		TextTruncate = Enum.TextTruncate.None,
		Position = UDim2.fromOffset(x, look.Title.Y),
		Size = UDim2.fromOffset(width, look.Title.H),
	})
	fit(title, look.Title.Size)
	local b = look.Building
	local pin = newImage(content, look.PinImage, Vector2.new(x, b.Y + 4), b.Pin)
	pin.ImageColor3 = b.Color -- tô cùng màu chữ toà (cần ảnh ghim TRẮNG: nb_pin_white)
	local buildingLabel = newLabel(content, {
		Name = "Building",
		Text = if b.Upper then string.upper(buildingName(t.building)) else buildingName(t.building),
		FontFace = b.Font,
		TextColor3 = b.Color,
		TextSize = b.Size,
		Position = UDim2.fromOffset(x + b.Pin.X + 6, b.Y),
		Size = UDim2.fromOffset(width - b.Pin.X - 6, b.H),
	})
	fit(buildingLabel, b.Size)

	-- Checklist: mỗi bước 2 dòng kẻ (việc, phòng); bước đang làm có tên phòng dài thì thêm 1 dòng nếu trang còn chỗ
	local extraLines = 0
	local chain = t.kind == "Chain"
	local gap = look.LineGap
	for i, s in t.steps do
		local lineY = look.FirstLine + (look.StepStartLine - 1 + (i - 1) * 2 + extraLines) * gap
		local locked = chain and not s.done and not t.done and i > t.step
		local current = not s.done and not locked and not t.done and (not chain or i == t.step)
		local fade = if s.done then look.DoneTransparency elseif locked then look.LockedTransparency else 0

		local box = newImage(content, look.BoxImage, Vector2.new(x, lineY - look.StepMid - look.Box / 2), Vector2.new(look.Box, look.Box))
		box.ImageTransparency = fade
		if s.done then
			newImage(content, look.CheckImage, Vector2.new(x + 2, lineY - look.StepMid - look.Check / 2 - 4), Vector2.new(look.Check, look.Check))
		end
		if current and chain then
			newImage(content, look.ArrowImage, Vector2.new(look.ArrowX, lineY - look.StepMid - look.Arrow.Y / 2), look.Arrow)
		end

		local stepX = look.StepTextX
		local stepW = right - stepX - look.CountWidth
		local stepSize = if current then look.StepNowSize else look.StepSize
		local stepLabel = newLabel(content, {
			Name = "Step" .. i,
			Text = s.text, -- không đánh số: đã có ô tích và thứ tự từ trên xuống
			TextSize = stepSize,
			TextTransparency = fade,
			Position = UDim2.fromOffset(stepX, lineY - 33 + look.TextDrop),
			Size = UDim2.fromOffset(stepW, 31),
		})
		fit(stepLabel, stepSize)
		if current then
			local line = newImage(content, look.UnderlineImage, Vector2.new(stepX - 2, lineY - 3), Vector2.new(0, 9))
			line.ScaleType = Enum.ScaleType.Stretch
			followWidth(stepLabel, line, 6, stepW)
		elseif s.done then
			local line = newImage(content, look.StrikeImage, Vector2.new(stepX - 2, lineY - 5), Vector2.new(0, 7)) -- ngang giữa thân chữ (chữ hạ TextDrop nên thấp hơn StepMid)
			line.ScaleType = Enum.ScaleType.Stretch
			line.ImageTransparency = 0.2
			followWidth(stepLabel, line, 4, stepW)
		end
		if s.max > 1 then
			newLabel(content, {
				Name = "Count" .. i,
				Text = string.format("%d/%d", math.min(s.count, s.max), s.max),
				FontFace = look.PrintFont,
				TextSize = look.CountSize,
				TextTransparency = fade,
				TextXAlignment = Enum.TextXAlignment.Right,
				Position = UDim2.fromOffset(right - look.CountWidth, lineY - 23),
				Size = UDim2.fromOffset(look.CountWidth, 22),
			})
		end
		-- dòng phòng
		local where = whereOf(t, s)
		if where ~= "" then
			local r = look.Room
			local size = if current then r.NowSize else r.Size
			local roomX = stepX + r.Indent
			local roomW = right - roomX
			local ink = if current then look.RedInk else look.Ink
			local transparency = if current then 0 else math.max(fade, look.RoomTransparency)
			local lines = 1
			if current and extraLines == 0 and #t.steps * 2 < look.LastLine then
				local wide = (utf8.len(where) or #where) * r.CharWidth * size
				if wide > roomW then
					lines = 2
					extraLines = 1
				end
			end
			local roomPin = newImage(content, look.PinImage, Vector2.new(stepX, lineY + gap - look.StepMid - r.Pin.Y / 2), r.Pin)
			roomPin.ImageColor3 = ink
			roomPin.ImageTransparency = transparency
			local room = newLabel(content, {
				Name = "Room" .. i,
				Text = where,
				TextSize = size,
				TextColor3 = ink,
				TextTransparency = transparency,
				TextWrapped = lines > 1,
				LineHeight = if lines > 1 then gap / size else 1,
				Position = UDim2.fromOffset(roomX, lineY + gap - 31 + look.TextDrop),
				Size = UDim2.fromOffset(roomW, 29 + (lines - 1) * gap),
			})
			fit(room, size)
		end
	end

	if t.done then
		local afterY = look.FirstLine + (look.StepStartLine - 1 + #t.steps * 2 + extraLines) * gap
		newLabel(content, {
			Name = "After",
			Text = "→ Back to the shift board for a new task.",
			TextSize = 29,
			TextColor3 = look.RedInk,
			Position = UDim2.fromOffset(x, afterY - 34 + look.TextDrop),
			Size = UDim2.fromOffset(width, 32),
		})
		local st = look.Stamp
		local stamp = newImage(content, look.StampImage, Vector2.new(st.X, st.Y), Vector2.new(st.W, st.H))
		stamp.AnchorPoint = Vector2.new(0.5, 0.5)
		stamp.Rotation = st.Rotation
		stamp.ZIndex = 3
		if stampShownFor ~= t.id and isOpen then
			-- đóng dấu: to rồi dập xuống
			stampShownFor = t.id
			local s = Instance.new("UIScale")
			s.Scale = 1.4
			s.Parent = stamp
			stamp.ImageTransparency = 1
			tween(s, 0.25, { Scale = 1 }, 0.1, Enum.EasingStyle.Back)
			tween(stamp, 0.15, { ImageTransparency = 0 }, 0.1)
		end
	end
end

-- Nút J: nhích ra, chấm cam, dòng ngắn bên cạnh
local function notify(message: string)
	if isOpen then
		return
	end
	badge.Visible = true
	peek.Text = message
	peekUntil = os.clock() + LOOK.PeekSeconds
	buttonHolder.Position = UDim2.fromOffset(-10, 0)
	tween(buttonHolder, 0.4, { Position = UDim2.fromOffset(0, 0) }, 0, Enum.EasingStyle.Back)
end

-- Vừa nhận việc: thẻ NEW TASK giữa màn hình bay vào nút sổ, nút nảy, chấm cam + viền nhấp nháy tới khi mở sổ
local function showNewTask(t: TaskInfo)
	if isOpen then
		return
	end
	local first = t.steps[1]
	TaskCard.Show({
		title = t.title,
		place = buildingName(t.building),
		first = if first then first.text else "",
		where = if first then whereOf(t, first) else "",
		pinImage = LOOK.PinImage,
	}, button, function()
		notify((if Util.isPhone() then LOOK.NewTaskHintPhone else LOOK.NewTaskHint))
		peekUntil = os.clock() + LOOK.HintSeconds
	end)
end

-- So với lần trước để biết vừa đổi gì (nhận việc, xong vật, xong bước, xong việc)
local function checkChanges()
	local t = activeTask()
	local snap = if t
		then {
			id = t.id,
			done = t.done,
			step = t.step,
			counts = (function()
				local c = {}
				for i, s in t.steps do
					c[i] = s.count
				end
				return c
			end)(),
			doneSteps = (function()
				local d = {}
				for i, s in t.steps do
					d[i] = s.done
				end
				return d
			end)(),
		}
		else nil
	local before = lastSnapshot
	lastSnapshot = snap
	if t == nil or snap == nil then
		return
	end
	if before == nil or before.id ~= snap.id then
		if before ~= nil or demoMode or player:GetAttribute("ActiveTask") ~= nil then
			showNewTask(t)
		end
		return
	end
	if snap.done and not before.done then
		notify("Task done · back to the shift board")
		return
	end
	for i, s in t.steps do
		if s.done and not before.doneSteps[i] then
			notify(string.format("Step %d/%d done", i, #t.steps))
			return
		end
		if snap.counts[i] ~= before.counts[i] and s.max > 1 then
			notify(string.format("%s %d/%d", s.text, math.min(s.count, s.max), s.max))
			return
		end
	end
end

local function markDirty()
	dirty = true
	checkChanges()
end

local function setOpen(open: boolean)
	if isOpen == open then
		return
	end
	isOpen = open
	if cursor then
		cursor.Set("Notebook", open)
	end
	if input and input.SetNotebookOpen then
		input.SetNotebookOpen(open)
	end
	if open then
		badge.Visible = false
		peekUntil = 0
		renderPage()
		holder.Visible = true
		book.Position = UDim2.fromOffset(0, LOOK.OpenOffsetY)
		tween(book, LOOK.OpenSeconds, { Position = UDim2.fromOffset(0, 0) }, 0, Enum.EasingStyle.Back)
	else
		holder.Visible = false
	end
	button.Visible = not open
end

local function updateScale()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local view = camera.ViewportSize
	local fit = math.min(view.X / Util.DesignSize.X, view.Y / Util.DesignSize.Y)
	for _, item in scaled do
		local k = math.clamp(fit, item.minScale, Util.MaxScale) * (item.size or 1)
		item.scale.Scale = k
		item.frame.Position = UDim2.new(item.screenPoint.X, item.offset.X * k, item.screenPoint.Y, item.offset.Y * k)
	end
end

local function addScaled(frame: Frame, screenPoint: Vector2, offset: Vector2, minScale: number, size: number)
	local s = Instance.new("UIScale")
	s.Parent = frame
	table.insert(scaled, { frame = frame, scale = s, screenPoint = screenPoint, offset = offset, minScale = minScale, size = size })
end

local function build()
	local look = LOOK
	gui = Instance.new("ScreenGui")
	gui.Name = "Notebook"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4 -- trên HUD, dưới MinigameUI
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	-- Sổ giữa màn hình
	holder = plainFrame("Book", look.Size, Vector2.zero, gui)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Visible = false
	addScaled(holder, Vector2.new(0.5, 0.5), Vector2.zero, look.MinScale, look.Scale)
	book = Instance.new("Frame") -- Frame thường (không CanvasGroup) để chữ vẽ nét, không bị làm mờ
	book.Name = "Page"
	book.BackgroundTransparency = 1
	book.Size = UDim2.fromOffset(look.Size.X, look.Size.Y)
	book.Rotation = look.Rotation
	book.Parent = holder
	local paper = newImage(book, look.BookImage, Vector2.zero, look.Size)
	paper.ScaleType = Enum.ScaleType.Stretch
	content = plainFrame("Content", look.Size, Vector2.zero, book)
	content.ZIndex = 2
	local foot = plainFrame("Footer", look.Size, Vector2.zero, book)
	foot.ZIndex = 2
	-- Nút [R] Close nằm TRONG trang, góc trên phải, cùng hàng chữ SỔ GIAO CA (mực in trên giấy)
	closeButton = Instance.new("TextButton")
	closeButton.Name = "CloseButton"
	closeButton.Text = if Util.isPhone() then "Close" else "[R]  Close"
	closeButton.FontFace = look.PrintFont
	closeButton.TextSize = look.Close.TextSize
	closeButton.TextColor3 = look.Ink
	closeButton.AutoButtonColor = false
	closeButton.BackgroundColor3 = look.Ink
	closeButton.BackgroundTransparency = 1
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.fromOffset(look.ContentRight, look.Close.Y)
	closeButton.Size = UDim2.fromOffset(look.Close.W, look.Close.H)
	closeButton.ZIndex = 5
	closeButton.Parent = book
	corner(closeButton, 6)
	local closeStroke = Instance.new("UIStroke")
	closeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	closeStroke.Color = look.Ink
	closeStroke.Transparency = 0.2
	closeStroke.Thickness = 2
	closeStroke.Parent = closeButton
	closeButton.MouseEnter:Connect(function()
		closeButton.BackgroundTransparency = 0.85
	end)
	closeButton.MouseLeave:Connect(function()
		closeButton.BackgroundTransparency = 1
	end)

	footerTeam = newLabel(foot, {
		Name = "Team",
		FontFace = look.PrintFont,
		TextSize = look.FooterSize,
		TextTransparency = 0.25,
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left, -- góc dưới trái, tránh dấu ĐÃ XONG ở góc dưới phải
		Position = UDim2.fromOffset(look.ContentX, look.FooterY),
		Size = UDim2.fromOffset(200, 20),
	})

	-- Nút J giữa mép phải
	local phone = Util.isPhone()
	local bs = if phone then Util.PhoneSideButton.Size else look.Button.Size
	local anchor = plainFrame("JButton", bs, Vector2.zero, gui)
	anchor.AnchorPoint = Vector2.new(1, 0.5)
	addScaled(anchor, Vector2.new(1, 0.5), Vector2.new(if phone then -Util.PhoneSideButton.Right else 0, look.ButtonGroupShift), 0.5, look.Button.Scale)
	buttonHolder = plainFrame("Slide", bs, Vector2.zero, anchor)
	button = Instance.new("TextButton")
	button.Name = "Button"
	button.Text = ""
	button.AutoButtonColor = false
	button.BackgroundColor3 = look.ButtonColor
	button.BackgroundTransparency = 0.28
	button.Size = UDim2.fromOffset(if phone then bs.X else bs.X + 12, bs.Y) -- thò ra ngoài mép phải để không thấy bo góc bên đó
	button.Parent = buttonHolder
	corner(button, 12)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Transparency = 0.88
	stroke.Parent = button
	buttonStroke = stroke
	local icon = newImage(button, look.IconImage, Vector2.new(if phone then (bs.X - look.Button.Icon.X) / 2 else 12, (bs.Y - look.Button.Icon.Y) / 2), look.Button.Icon)
	icon.ImageColor3 = look.TextColor
	local key = Instance.new("TextLabel")
	key.BackgroundColor3 = Color3.new(0, 0, 0)
	key.BackgroundTransparency = 0.4
	key.Position = UDim2.fromOffset(46, (bs.Y - 20) / 2)
	key.Size = UDim2.fromOffset(20, 20)
	key.Font = Enum.Font.GothamBold
	key.TextSize = 11
	key.TextColor3 = look.TextColor
	key.Text = "R" -- R mở sổ (J vẫn dùng được, Input "TaskList")
	key.Visible = not Util.isPhone()
	key.Parent = button
	corner(key, 4)
	local keyStroke = Instance.new("UIStroke")
	keyStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	keyStroke.Color = look.TextColor
	keyStroke.Transparency = 0.5
	keyStroke.Parent = key
	badge = plainFrame("Badge", Vector2.new(9, 9), Vector2.new(7, 6), button)
	badge.BackgroundTransparency = 0
	badge.BackgroundColor3 = look.BadgeColor
	badge.Visible = false
	corner(badge, 5)
	badgeRing = plainFrame("BadgeRing", Vector2.new(9, 9), Vector2.zero, button)
	badgeRing.AnchorPoint = Vector2.new(0.5, 0.5)
	badgeRing.Position = UDim2.fromOffset(badge.Position.X.Offset + 4.5, badge.Position.Y.Offset + 4.5)
	badgeRing.BackgroundTransparency = 1
	badgeRing.Visible = false
	corner(badgeRing, 99)
	badgeRingStroke = Instance.new("UIStroke")
	badgeRingStroke.Color = look.BadgeColor
	badgeRingStroke.Thickness = 2
	badgeRingStroke.Parent = badgeRing
	peek = Instance.new("TextLabel")
	peek.Name = "Peek"
	peek.AnchorPoint = Vector2.new(1, 0.5)
	peek.AutomaticSize = Enum.AutomaticSize.X
	peek.Position = UDim2.new(0, -8, 0.5, 0)
	peek.Size = UDim2.fromOffset(0, 26)
	peek.BackgroundColor3 = look.ButtonColor
	peek.BackgroundTransparency = 1
	peek.TextTransparency = 1
	peek.FontFace = look.PrintFont
	peek.TextSize = 13
	peek.TextColor3 = look.TextColor
	peek.RichText = true
	peek.Parent = buttonHolder
	corner(peek, 6)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 9)
	pad.PaddingRight = UDim.new(0, 9)
	pad.Parent = peek
end

local function watch(folder: Instance)
	local function hook(row: Instance)
		row.AttributeChanged:Connect(markDirty)
	end
	for _, row in folder:GetChildren() do
		hook(row)
	end
	folder.ChildAdded:Connect(function(row)
		hook(row)
		markDirty()
	end)
	folder.ChildRemoved:Connect(markDirty)
	markDirty()
end

function Notebook.Init(controllers: { [string]: any })
	input = controllers.Input
	cursor = controllers.Cursor
	TaskCard.SetAudio(controllers.Audio)
	build()
end

function Notebook.Start()
	gui.Parent = player:WaitForChild("PlayerGui")
	updateScale()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end

	if input then
		input.Pressed:Connect(function(action: string)
			if action == "TaskList" then
				setOpen(true)
			elseif action == "NotebookClose" then
				setOpen(false)
			end
		end)
	end
	button.Activated:Connect(function()
		setOpen(true)
	end)
	closeButton.Activated:Connect(function()
		setOpen(false)
	end)

	player:GetAttributeChangedSignal("ActiveTask"):Connect(markDirty)
	task.spawn(function()
		local state = ReplicatedStorage:WaitForChild("NightState")
		nightState = state
		state.AttributeChanged:Connect(function(name: string)
			if name == "TasksDone" or name == "TasksTotal" then
				dirty = true
			end
		end)
		local folder = state:FindFirstChild("Tasks")
		if folder then
			watch(folder)
		end
		state.ChildAdded:Connect(function(child)
			if child.Name == "Tasks" then
				watch(child)
			end
		end)
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		if isOpen and dirty then
			renderPage()
		end
		local showPeek = os.clock() < peekUntil
		peek.TextTransparency = Util.approach(peek.TextTransparency, if showPeek then 0 else 1, 10, dt)
		peek.BackgroundTransparency = 0.2 + 0.8 * peek.TextTransparency
		-- Chấm cam: mỗi giây một vòng lan ra rồi mờ dần
		badgeRing.Visible = badge.Visible and button.Visible
		if badgeRing.Visible then
			local ringLook = LOOK.BadgeRing
			local phase = (os.clock() % ringLook.Seconds) / ringLook.Seconds
			local d = 9 * (1 + (ringLook.Grow - 1) * phase)
			badgeRing.Size = UDim2.fromOffset(d, d)
			badgeRingStroke.Transparency = phase
		end
		-- Còn cập nhật chưa xem (chấm cam): viền nút nhấp nháy cam
		if badge.Visible then
			local wave = 0.5 + 0.5 * math.sin(os.clock() * 4.5)
			buttonStroke.Color = LOOK.PulseColor
			buttonStroke.Thickness = 2
			buttonStroke.Transparency = 0.1 + 0.6 * wave
		elseif buttonStroke.Thickness ~= 1 then
			buttonStroke.Color = Color3.new(1, 1, 1)
			buttonStroke.Thickness = 1
			buttonStroke.Transparency = 0.88
		end
	end)

	if LOOK.Demo then
		local nightList = (Defs.NightTemplates :: any)[1]
		for _, key in (nightList or {}) :: { string } do
			table.insert(demoKeys, key)
		end
		local command = Instance.new("TextChatCommand")
		command.Name = "NotebookDemoCommand"
		command.PrimaryAlias = "/so"
		command.Triggered:Connect(function(_source: TextSource, message: string)
			local arg = string.match(message, "^%S+%s+(%S+)") or ""
			local lower = string.lower(arg)
			if lower == "buoc" then
				if demoTask and not demoTask.done then
					demoAdvance(demoTask)
				end
			elseif lower == "xong" then
				local t = demoTask
				if t then
					while not t.done do
						demoAdvance(t)
					end
				end
			elseif lower == "trong" then
				demoMode, demoTask = true, nil
			elseif lower == "dong" then
				-- /so dong            bật/tắt vạch căn dòng
				-- /so dong 196 34     đổi dòng kẻ đầu và khoảng cách rồi vẽ lại (chỉ trong lượt chơi này)
				local first, gap = string.match(message, "^%S+%s+%S+%s+(%-?[%d%.]+)%s+([%d%.]+)")
				if first and gap then
					(LOOK :: any).FirstLine = tonumber(first);
					(LOOK :: any).LineGap = tonumber(gap)
					drawGuides(true)
				else
					drawGuides(guideLayer == nil)
				end
				dirty = true
				print(`[Notebook] FirstLine = {LOOK.FirstLine}, LineGap = {LOOK.LineGap}`)
				return
			elseif lower == "tat" then
				demoMode, demoTask = false, nil
				lastSnapshot = nil
			else
				-- /so (việc kế tiếp), /so 3 (việc thứ 3), /so CatHoSo (theo mã)
				local key: string? = nil
				local index = tonumber(arg)
				if index then
					key = demoKeys[index]
				elseif arg ~= "" then
					for _, k in demoKeys do
						if string.lower(k) == lower then
							key = k
						end
					end
				else
					local current = demoTask and string.sub(demoTask.id, 6) or ""
					local i = table.find(demoKeys, current) or 0
					key = demoKeys[i % #demoKeys + 1]
				end
				local t = if key then demoBuild(key) else nil
				if t == nil then
					print("[Notebook] /so <1-" .. #demoKeys .. " hoặc mã>: " .. table.concat(demoKeys, ", ") .. " · /so buoc · /so xong · /so trong · /so tat")
					return
				end
				demoMode, demoTask = true, t
				setOpen(true)
			end
			markDirty()
			local t = demoTask
			print("[Notebook] thử:", if not demoMode then "(theo server)" elseif t == nil then "(chưa nhận việc)" else `{t.title} · bước {t.step}/{#t.steps}{if t.done then " · XONG" else ""}`)
		end)
		command.Parent = TextChatService
	end
end

return Notebook
