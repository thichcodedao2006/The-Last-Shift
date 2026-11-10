--!strict
-- Controllers/Presentation/HUD/Notebook (cụm K7 Trình bày, phía client)
-- Sổ tay nhiệm vụ, kiểu sổ ghi chép của Demonologist: bấm J mở sổ giữa màn hình, mỗi trang một nhiệm vụ.
--   Trang: "SỔ GIAO CA · Đêm n", số trang; tên nhiệm vụ (task phụ có nhãn "(Phụ)"), toà làm nhiệm vụ;
--   rồi checklist các bước trên giấy kẻ dòng: ô tích, "1. Việc cần làm", số vật (2/4); dòng dưới ghi phòng
--   ("ở Phòng GV 1, Phòng GV 2"), bước làm ở toà khác (bước chung ở 41) thì ghi thêm tên toà.
--   Bước xong: gạch ngang, ô có dấu x. Task chuỗi: bước chưa mở mờ hơn. Task xong: dấu đỏ "ĐÃ XONG".
--   Chuột vẫn khoá (góc nhìn thứ nhất): lật trang bằng Q / E, đóng bằng J. Khi sổ mở, Input bật context
--   "Notebook" nên E lật trang chứ không tương tác (Input.SetNotebookOpen).
--   Thứ tự trang: task chính trước, task phụ sau, cùng nhóm theo Order. Mở sổ lần đầu thì tới task chưa xong đầu tiên.
--   Đọc ReplicatedStorage.NightState.Tasks/<mã> (Title, Building, Main, Order, Kind, Step, Done, và mỗi bước i:
--   S<i>Text, S<i>Building, S<i>Rooms, S<i>Count, S<i>Max, S<i>Done) và NightState (Night, TasksDone, TasksMin, TasksTotal).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Defs = require(ReplicatedStorage.Shared.Defs)
local Util = require(script.Parent.Util)

local corner = Util.corner
local tween = Util.tween

local Notebook = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	PageSize = Vector2.new(560, 740),
	Rotation = -1.5, -- sổ hơi nghiêng như đang cầm tay
	MinScale = 0.45,
	Paper = Color3.fromRGB(239, 230, 207),
	PaperEdge = Color3.fromRGB(196, 182, 150),
	Ink = Color3.fromRGB(35, 50, 74), -- mực xanh đen
	LockedTransparency = 0.55, -- bước chưa mở của task chuỗi
	DoneTransparency = 0.35, -- bước đã xong
	RoomTransparency = 0.2, -- dòng phòng nhạt hơn chữ của bước
	DoneColor = Color3.fromRGB(46, 125, 70),
	Margin = { X = 70, Color = Color3.fromRGB(192, 80, 77), Transparency = 0.35 },
	Rule = { Top = 176, Gap = 34, Bottom = 660, Color = Color3.fromRGB(140, 168, 200), Transparency = 0.5 },
	Spine = { Width = 24, Color = Color3.fromRGB(62, 46, 36), Rings = 9, Ring = 12 },
	Shadow = { Offset = Vector2.new(10, 12), Transparency = 0.55 },
	PadRight = 26,
	Font = Font.new("rbxasset://fonts/families/RobotoMono.json"), -- có dấu tiếng Việt
	FontBold = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	HeaderSize = 15,
	TitleSize = 32,
	BuildingSize = 19,
	StepSize = 20,
	RoomSize = 16,
	HintSize = 15,
	Box = 16, -- ô tích
	MinorTag = "(Phụ)",
	Stamp = { Text = "ĐÃ XONG", Color = Color3.fromRGB(176, 38, 38), Size = 28, Rotation = -12 },
	OpenSeconds = 0.22,
	OpenOffsetY = 50, -- sổ trượt lên từ dưới bấy nhiêu px
	FlipSeconds = 0.16,
	FlipOffsetX = 28, -- nội dung trang trượt ngang khi lật
}

type StepInfo = { text: string, building: string, rooms: string, count: number, max: number, done: boolean }
type Page = {
	id: string,
	title: string,
	building: string, -- mã toà
	main: boolean,
	order: number,
	kind: string,
	step: number,
	done: boolean,
	steps: { StepInfo },
}

local nightState: Instance? = nil
local source: Instance? = nil
local input: any = nil
local holder: Frame
local lift: Frame -- khung trượt lên khi mở (holder do HUD đặt vị trí theo màn hình)
local group: CanvasGroup
local content: Frame
local header: TextLabel
local pageLabel: TextLabel
local summary: TextLabel
local pages: { Page } = {}
local currentId: string? = nil
local isOpen = false
local dirty = false
local openToken = 0

local function escape(text: string): string
	return (string.gsub(string.gsub(string.gsub(text, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"))
end

local function number(value: any, default: number): number
	return if type(value) == "number" then value else default
end

local function buildingName(code: string): string
	if code == "" then
		return ""
	end
	return (Defs.Buildings :: any)[code] or ("Toà " .. code)
end

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local look = LOOK
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.FontFace = look.Font
	t.TextColor3 = look.Ink
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.TextYAlignment = Enum.TextYAlignment.Bottom
	t.TextTruncate = Enum.TextTruncate.AtEnd
	t.RichText = true
	for k, v in props do
		(t :: any)[k] = v
	end
	t.Parent = parent
	return t
end

local function frame(parent: Instance, size: UDim2, position: UDim2, color: Color3, transparency: number): Frame
	local f = Instance.new("Frame")
	f.BorderSizePixel = 0
	f.Size = size
	f.Position = position
	f.BackgroundColor3 = color
	f.BackgroundTransparency = transparency
	f.Parent = parent
	return f
end

local function build(ctx: Util.Context)
	local look = LOOK
	local size = look.PageSize

	holder = Instance.new("Frame")
	holder.Name = "Notebook"
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.Size = UDim2.fromOffset(size.X, size.Y)
	holder.BackgroundTransparency = 1
	holder.Visible = false
	holder.ZIndex = 20
	holder.Parent = ctx.gui
	local scale = Instance.new("UIScale")
	scale.Parent = holder
	ctx.addScaled({ frame = holder, scale = scale, screenPoint = Vector2.new(0.5, 0.5), offset = Vector2.zero, minScale = look.MinScale })

	lift = frame(holder, UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Color3.new(), 1)
	lift.Name = "Lift"

	local shadow = frame(lift, UDim2.fromScale(1, 1), UDim2.fromOffset(look.Shadow.Offset.X, look.Shadow.Offset.Y), Color3.new(0, 0, 0), look.Shadow.Transparency)
	shadow.Name = "Shadow"
	shadow.Rotation = look.Rotation
	corner(shadow, 8)

	group = Instance.new("CanvasGroup")
	group.Name = "Page"
	group.Size = UDim2.fromScale(1, 1)
	group.BackgroundColor3 = look.Paper
	group.BorderSizePixel = 0
	group.Rotation = look.Rotation
	group.Parent = lift
	corner(group, 8)
	local edge = Instance.new("UIStroke")
	edge.Color = look.PaperEdge
	edge.Thickness = 2
	edge.Parent = group

	-- Giấy kẻ dòng, lề đỏ, gáy sổ có khoen
	local rule = look.Rule
	for y = rule.Top, rule.Bottom, rule.Gap do
		frame(group, UDim2.new(1, -look.Spine.Width, 0, 1), UDim2.fromOffset(look.Spine.Width, y), rule.Color, rule.Transparency)
	end
	frame(group, UDim2.new(0, 2, 1, 0), UDim2.fromOffset(look.Margin.X, 0), look.Margin.Color, look.Margin.Transparency)
	local spine = look.Spine
	frame(group, UDim2.new(0, spine.Width, 1, 0), UDim2.fromOffset(0, 0), spine.Color, 0)
	for i = 1, spine.Rings do
		local y = (i - 0.5) / spine.Rings * size.Y - spine.Ring / 2
		local ring = frame(group, UDim2.fromOffset(spine.Ring, spine.Ring), UDim2.fromOffset(spine.Width - spine.Ring / 2, y), look.Paper, 0)
		corner(ring, spine.Ring)
		local stroke = Instance.new("UIStroke")
		stroke.Color = spine.Color
		stroke.Thickness = 2
		stroke.Parent = ring
	end

	local textX = look.Margin.X + 14
	local textW = size.X - textX - look.PadRight
	header = label(group, {
		Name = "Header",
		Text = "SỔ GIAO CA",
		FontFace = look.FontBold,
		TextSize = look.HeaderSize,
		TextTransparency = 0.35,
		Position = UDim2.fromOffset(textX, 16),
		Size = UDim2.fromOffset(textW, 24),
	})
	pageLabel = label(group, {
		Name = "PageNumber",
		TextSize = look.HeaderSize,
		TextTransparency = 0.35,
		TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.fromOffset(textX, 16),
		Size = UDim2.fromOffset(textW, 24),
	})

	content = frame(group, UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Color3.new(), 1)
	content.Name = "Content"

	summary = label(group, {
		Name = "Summary",
		TextSize = look.HintSize,
		TextTransparency = 0.25,
		Position = UDim2.fromOffset(textX, size.Y - 70),
		Size = UDim2.fromOffset(textW, 22),
	})
	label(group, {
		Name = "Hint",
		Text = "[Q] trang trước    [E] trang sau    [J] đóng sổ",
		TextSize = look.HintSize,
		TextTransparency = 0.45,
		Position = UDim2.fromOffset(textX, size.Y - 42),
		Size = UDim2.fromOffset(textW, 22),
	})
end

-- Đọc NightState.Tasks thành danh sách trang: task chính trước, task phụ sau, cùng nhóm theo Order
local function readPages(): { Page }
	local list: { Page } = {}
	local folder = source
	if folder == nil then
		return list
	end
	for _, child in folder:GetChildren() do
		local stepMax = number(child:GetAttribute("StepMax"), 1)
		local steps: { StepInfo } = {}
		for i = 1, stepMax do
			local text = child:GetAttribute(`S{i}Text`)
			if type(text) ~= "string" then
				break -- server bản cũ chưa ghi từng bước
			end
			local code = child:GetAttribute(`S{i}Building`)
			local rooms = child:GetAttribute(`S{i}Rooms`)
			table.insert(steps, {
				text = text,
				building = if type(code) == "string" then code else "",
				rooms = if type(rooms) == "string" then rooms else "",
				count = number(child:GetAttribute(`S{i}Count`), 0),
				max = number(child:GetAttribute(`S{i}Max`), 1),
				done = child:GetAttribute(`S{i}Done`) == true,
			})
		end
		local title = child:GetAttribute("Title")
		local building = child:GetAttribute("Building")
		local kind = child:GetAttribute("Kind")
		table.insert(list, {
			id = child.Name,
			title = if type(title) == "string" and title ~= "" then title else child.Name,
			building = if type(building) == "string" then building else "",
			main = child:GetAttribute("Main") ~= false,
			order = number(child:GetAttribute("Order"), math.huge),
			kind = if type(kind) == "string" then kind else "Chain",
			step = number(child:GetAttribute("Step"), 1),
			done = child:GetAttribute("Done") == true,
			steps = steps,
		})
	end
	table.sort(list, function(a, b)
		if a.main ~= b.main then
			return a.main
		end
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.id < b.id
	end)
	return list
end

local function indexOf(id: string?): number?
	for i, page in pages do
		if page.id == id then
			return i
		end
	end
	return nil
end

-- Trang chưa xong đầu tiên (mở sổ lần đầu), không có thì trang 1
local function firstOpenPage(): string?
	for _, page in pages do
		if not page.done then
			return page.id
		end
	end
	return if pages[1] then pages[1].id else nil
end

local function writeSummary()
	local state = nightState
	if state == nil then
		return
	end
	local done = number(state:GetAttribute("TasksDone"), 0)
	local total = number(state:GetAttribute("TasksTotal"), #pages)
	local need = number(state:GetAttribute("TasksMin"), 0)
	local reached = if need > 0 and done >= need then " — đã đủ tối thiểu" else ""
	summary.Text = string.format("Đã xong %d/%d · tối thiểu %d%s", done, total, need, reached)
	local night = state:GetAttribute("Night")
	header.Text = if type(night) == "number" then string.format("SỔ GIAO CA · Đêm %d", night) else "SỔ GIAO CA"
end

-- Vẽ lại trang hiện tại
local function renderPage()
	local look = LOOK
	for _, child in content:GetChildren() do
		child:Destroy()
	end
	writeSummary()
	local textX = look.Margin.X + 14
	local textW = look.PageSize.X - textX - look.PadRight

	local index = indexOf(currentId)
	if index == nil then
		currentId = firstOpenPage()
		index = indexOf(currentId)
	end
	if index == nil then
		pageLabel.Text = ""
		label(content, {
			Text = "Chưa có nhiệm vụ nào trong ca này.",
			TextSize = look.StepSize,
			TextTransparency = 0.3,
			Position = UDim2.fromOffset(textX, look.Rule.Top - look.Rule.Gap),
			Size = UDim2.fromOffset(textW, look.Rule.Gap - 4),
		})
		return
	end
	local page = pages[index :: number]
	pageLabel.Text = string.format("Trang %d/%d", index, #pages)

	-- Tên nhiệm vụ và toà
	local minor = if page.main then "" else string.format('<font size="%d" transparency="0.4">%s </font>', look.BuildingSize, look.MinorTag)
	label(content, {
		Name = "Title",
		Text = minor .. escape(page.title),
		FontFace = look.FontBold,
		TextSize = look.TitleSize,
		TextColor3 = if page.done then look.DoneColor else look.Ink,
		Position = UDim2.fromOffset(textX, 50),
		Size = UDim2.fromOffset(textW, 44),
	})
	local building = buildingName(page.building)
	label(content, {
		Name = "Building",
		Text = if building ~= "" then "Toà: " .. escape(building) else "",
		TextSize = look.BuildingSize,
		TextTransparency = 0.15,
		Position = UDim2.fromOffset(textX, 98),
		Size = UDim2.fromOffset(textW, 28),
	})
	if page.done then
		local stamp = look.Stamp
		local mark = label(content, {
			Name = "Stamp",
			Text = stamp.Text,
			FontFace = look.FontBold,
			TextSize = stamp.Size,
			TextColor3 = stamp.Color,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Center,
			TextTruncate = Enum.TextTruncate.None,
			Rotation = stamp.Rotation,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromOffset(look.PageSize.X - look.PadRight, 52),
			Size = UDim2.fromOffset(170, 48),
		})
		local border = Instance.new("UIStroke")
		border.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		border.Color = stamp.Color
		border.Thickness = 3
		border.Parent = mark
	end

	if #page.steps == 0 then
		label(content, {
			Text = "(chưa có chi tiết từng bước)",
			TextSize = look.RoomSize,
			TextTransparency = 0.4,
			Position = UDim2.fromOffset(textX, look.Rule.Top - look.Rule.Gap),
			Size = UDim2.fromOffset(textW, look.Rule.Gap - 4),
		})
		return
	end

	-- Mỗi bước 2 dòng kẻ: dòng việc cần làm, dòng phòng
	local gap = look.Rule.Gap
	local line = 0
	local function lineY(n: number): number
		return look.Rule.Top + (n - 1) * gap -- chữ đứng trên dòng kẻ thứ n
	end
	for i, step in page.steps do
		line += 1
		local locked = page.kind == "Chain" and not step.done and not page.done and i > page.step
		local fade = if step.done then look.DoneTransparency elseif locked then look.LockedTransparency else 0
		local y = lineY(line) - gap + 4

		-- Ô tích
		local box = frame(content, UDim2.fromOffset(look.Box, look.Box), UDim2.fromOffset(textX, y + (gap - 4 - look.Box) - 4), look.Paper, 1)
		local stroke = Instance.new("UIStroke")
		stroke.Color = look.Ink
		stroke.Thickness = 2
		stroke.Transparency = fade
		stroke.Parent = box
		if step.done then
			label(box, {
				Text = "x",
				FontFace = look.FontBold,
				TextSize = look.Box + 4,
				TextColor3 = look.DoneColor,
				TextXAlignment = Enum.TextXAlignment.Center,
				TextYAlignment = Enum.TextYAlignment.Center,
				Size = UDim2.fromScale(1, 1),
			})
		end

		local stepX = textX + look.Box + 12
		local stepW = textW - look.Box - 12
		local text = string.format("%d. %s", i, escape(step.text))
		if step.done then
			text = "<s>" .. text .. "</s>"
		end
		local count = if step.max > 1 then string.format("%d/%d", math.min(step.count, step.max), step.max) else ""
		label(content, {
			Text = text,
			TextSize = look.StepSize,
			TextTransparency = fade,
			TextColor3 = if step.done then look.DoneColor else look.Ink,
			Position = UDim2.fromOffset(stepX, y),
			Size = UDim2.fromOffset(stepW - 56, gap - 4),
		})
		if count ~= "" then
			label(content, {
				Text = count,
				TextSize = look.StepSize,
				TextTransparency = fade,
				TextColor3 = if step.done then look.DoneColor else look.Ink,
				TextXAlignment = Enum.TextXAlignment.Right,
				Position = UDim2.fromOffset(stepX, y),
				Size = UDim2.fromOffset(stepW, gap - 4),
			})
		end

		-- Dòng phòng: phòng của bước; bước làm ở toà khác (bước chung ở 41) thì ghi thêm tên toà
		line += 1
		local where: { string } = {}
		if step.building ~= "" and step.building ~= page.building then
			table.insert(where, buildingName(step.building))
		end
		if step.rooms ~= "" then
			table.insert(where, step.rooms)
		end
		if #where == 0 and building ~= "" then
			table.insert(where, building)
		end
		label(content, {
			Text = if #where > 0 then "ở " .. escape(table.concat(where, " · ")) else "",
			TextSize = look.RoomSize,
			TextTransparency = math.min(1, fade + look.RoomTransparency),
			Position = UDim2.fromOffset(stepX, lineY(line) - gap + 6),
			Size = UDim2.fromOffset(stepW, gap - 6),
		})
	end
end

local function setOpen(open: boolean)
	if isOpen == open then
		return
	end
	isOpen = open
	if input and input.SetNotebookOpen then
		input.SetNotebookOpen(open)
	end
	openToken += 1
	local token = openToken
	local look = LOOK
	if open then
		pages = readPages()
		if indexOf(currentId) == nil then
			currentId = firstOpenPage()
		end
		renderPage()
		holder.Visible = true
		group.GroupTransparency = 1
		lift.Position = UDim2.fromOffset(0, look.OpenOffsetY)
		tween(group, look.OpenSeconds, { GroupTransparency = 0 })
		tween(lift, look.OpenSeconds, { Position = UDim2.fromOffset(0, 0) }, 0, Enum.EasingStyle.Back)
	else
		tween(group, look.OpenSeconds, { GroupTransparency = 1 })
		tween(lift, look.OpenSeconds, { Position = UDim2.fromOffset(0, look.OpenOffsetY) }).Completed:Connect(function()
			if token == openToken then
				holder.Visible = false
			end
		end)
	end
end

local function flip(direction: number)
	if not isOpen or #pages == 0 then
		return
	end
	local index = indexOf(currentId) or 1
	index = (index - 1 + direction) % #pages + 1
	currentId = pages[index].id
	renderPage()
	content.Position = UDim2.fromOffset(direction * LOOK.FlipOffsetX, 0)
	tween(content, LOOK.FlipSeconds, { Position = UDim2.fromOffset(0, 0) })
end

local function watchSource(folder: Instance)
	source = folder
	local function watchChild(child: Instance)
		child.AttributeChanged:Connect(function()
			dirty = true
		end)
	end
	for _, child in folder:GetChildren() do
		watchChild(child)
	end
	folder.ChildAdded:Connect(function(child)
		watchChild(child)
		dirty = true
	end)
	folder.ChildRemoved:Connect(function()
		dirty = true
	end)
	dirty = true
end

function Notebook.Build(ctx: Util.Context)
	build(ctx)
end

function Notebook.Start(ctx: Util.Context)
	nightState = ctx.nightState
	input = ctx.controllers.Input
	if input then
		input.Pressed:Connect(function(action: string)
			if action == "TaskList" then
				setOpen(true)
			elseif action == "NotebookClose" then
				setOpen(false)
			elseif action == "PagePrev" then
				flip(-1)
			elseif action == "PageNext" then
				flip(1)
			end
		end)
	end
	local state = nightState
	if state == nil then
		return
	end
	state.AttributeChanged:Connect(function()
		dirty = true
	end)
	local existing = state:FindFirstChild("Tasks")
	if existing then
		watchSource(existing)
	else
		local conn: RBXScriptConnection
		conn = state.ChildAdded:Connect(function(child)
			if child.Name == "Tasks" then
				conn:Disconnect()
				watchSource(child)
			end
		end)
	end
end

-- Mỗi khung hình: dữ liệu đổi trong lúc sổ đang mở thì vẽ lại trang (đóng thì đợi lần mở sau)
function Notebook.Render(_dt: number, _now: number)
	if dirty and isOpen then
		dirty = false
		pages = readPages()
		renderPage()
	end
end

return Notebook
