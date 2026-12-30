--!strict
-- Controllers/Presentation/TaskBoard (cụm K7 Trình bày, phía client)
-- Bảng giao task trong nhà bảo vệ 41: liệt kê task của đêm để người chơi đọc lúc vào ca (C1.1).
--   Bảng là Part có tag "TaskBoard", trong có SurfaceGui và TextLabel tiêu đề (giữ nguyên chữ của Builder).
--   Code thu tiêu đề lên phần trên, thêm TextLabel "TaskList" phía dưới. Chỉ đổi trên client, không gửi gì lên server.
--   Đọc NightState.Tasks/<mã> (Title, Building, Main, Order, Done) và NightState (Phase, TasksDone, TasksTotal, TasksMin), giống sổ giao ca (Presentation/Notebook).
--   Thứ tự: task chính trước, task phụ sau, cùng nhóm theo Order. Task xong gạch ngang, chữ xanh.
--   StreamingEnabled: ở xa bảng có thể bị gỡ rồi tới lại thành instance mới, nên dựng lại mỗi lần tag xuất hiện.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Defs = require(ReplicatedStorage.Shared.Defs)
local BuildingNames = require(script.Parent.HUD.BuildingNames) -- tên toà hiển thị (tiếng Anh)

local TaskBoard = {}

local TAG = "TaskBoard"
local LIST_NAME = "TaskList"

-- Thông số hình ảnh, không phải số cân bằng game
local LOOK = {
	PixelsPerStud = 100, -- bảng 8×4,5 stud thành 800×450 px; mức 30 của map làm chữ nhòe
	TitleHeight = 0.22, -- phần trên cho tiêu đề "BẢNG GIAO TASK"
	PadX = 0.05,
	PadY = 0.03,
	MaxTextSize = 34, -- ít task thì chữ không phình quá to
	DimTransparency = 0.45, -- tên tòa, nhãn (Phụ), dòng tối thiểu
	DoneColor = "#96FFAA",
	GateColor = "#FFD25A",
	MinorTag = "(Side)",
	Title = "SHIFT BOARD", -- tiêu đề bảng; ghi đè chữ Builder đặt trên map (map còn ghi tiếng Việt)
}

type Board = { list: TextLabel }
type Row = { title: string, building: string, main: boolean, order: number, done: boolean }

local nightState: Instance = nil :: any
local boards: { [Instance]: Board } = {}
local renderQueued = false

local function escape(text: string): string
	return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function dim(text: string): string
	return `<font transparency="{LOOK.DimTransparency}">{text}</font>`
end

local function readRows(): { Row }
	local rows: { Row } = {}
	local folder = nightState:FindFirstChild("Tasks")
	if folder == nil then
		return rows
	end
	for _, child in folder:GetChildren() do
		local title = child:GetAttribute("Title")
		local code = child:GetAttribute("Building")
		local order = child:GetAttribute("Order")
		table.insert(rows, {
			title = if typeof(title) == "string" and title ~= "" then title else child.Name,
			building = if typeof(code) == "string" and code ~= ""
				then BuildingNames.Get(code)
				else "",
			main = child:GetAttribute("Main") ~= false,
			order = if typeof(order) == "number" then order else math.huge,
			done = child:GetAttribute("Done") == true,
		})
	end
	table.sort(rows, function(a, b)
		if a.main ~= b.main then
			return a.main
		end
		return a.order < b.order
	end)
	return rows
end

local function buildText(): string
	local phase = nightState:GetAttribute("Phase")
	local rows = readRows()
	if #rows == 0 then
		return if phase == nil or phase == "Waiting"
			then dim("Waiting for the shift to start…")
			else dim("No tasks tonight")
	end

	local lines: { string } = {}
	if phase == "Gate" then
		table.insert(lines, `<font color="{LOOK.GateColor}">6 AM · The gate is open. Get out!</font>`)
	end
	for _, row in rows do
		local text = escape(row.title)
		if row.building ~= "" then
			text ..= " " .. dim("· " .. escape(row.building))
		end
		if not row.main then
			text = dim(LOOK.MinorTag) .. " " .. text
		end
		if row.done then
			text = `<font color="{LOOK.DoneColor}"><s>{text}</s></font>`
		end
		table.insert(lines, "• " .. text)
	end
	local done = nightState:GetAttribute("TasksDone")
	local total = nightState:GetAttribute("TasksTotal")
	local minimum = nightState:GetAttribute("TasksMin")
	if typeof(done) == "number" and typeof(total) == "number" and total > 0 then
		-- Chưa đủ số tối thiểu thì ghi thêm, vì thiếu là đồng hồ khoá ở 5h
		local need = if typeof(minimum) == "number" and done < minimum then ` · {minimum} required` else ""
		table.insert(lines, dim(`Done: {done}/{total}{need}`))
	end
	return table.concat(lines, "\n")
end

local function render()
	renderQueued = false
	local text = buildText()
	for _, board in boards do
		board.list.Text = text
	end
end

-- Nhiều Attribute đổi cùng frame (task xong đổi Done, TasksDone…) chỉ vẽ lại một lần
local function queueRender()
	if not renderQueued then
		renderQueued = true
		task.defer(render)
	end
end

local function attach(part: Instance)
	if boards[part] then
		return
	end
	local gui = part:FindFirstChildWhichIsA("SurfaceGui") or part:WaitForChild("SurfaceGui", 5)
	if gui == nil or not gui:IsA("SurfaceGui") then
		warn(`[TaskBoard] {part:GetFullName()} thiếu SurfaceGui`)
		return
	end
	if boards[part] or part.Parent == nil then
		return -- đã dựng trong lúc chờ, hoặc bảng vừa bị gỡ
	end
	gui.PixelsPerStud = LOOK.PixelsPerStud

	local title = gui:FindFirstChildWhichIsA("TextLabel")
	if title then
		title.Text = LOOK.Title
		title.Position = UDim2.fromScale(0, 0)
		title.Size = UDim2.fromScale(1, LOOK.TitleHeight)
	end

	local list = Instance.new("TextLabel")
	list.Name = LIST_NAME
	list.BackgroundTransparency = 1
	list.Position = UDim2.fromScale(0, LOOK.TitleHeight)
	list.Size = UDim2.fromScale(1, 1 - LOOK.TitleHeight)
	list.FontFace = if title
		then Font.new(title.FontFace.Family, Enum.FontWeight.Medium)
		else Font.new("rbxasset://fonts/families/Roboto.json", Enum.FontWeight.Medium)
	list.TextColor3 = if title then title.TextColor3 else Color3.new(1, 1, 1)
	list.RichText = true
	list.TextScaled = true
	list.TextWrapped = true
	list.TextXAlignment = Enum.TextXAlignment.Left
	list.TextYAlignment = Enum.TextYAlignment.Top

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(LOOK.PadX, 0)
	padding.PaddingRight = UDim.new(LOOK.PadX, 0)
	padding.PaddingTop = UDim.new(LOOK.PadY, 0)
	padding.PaddingBottom = UDim.new(LOOK.PadY, 0)
	padding.Parent = list

	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = LOOK.MaxTextSize
	limit.Parent = list

	list.Text = buildText()
	list.Parent = gui
	boards[part] = { list = list }
end

function TaskBoard.Start()
	nightState = ReplicatedStorage:WaitForChild("NightState")

	nightState.AttributeChanged:Connect(function(name: string)
		if name == "Phase" or name == "TasksDone" or name == "TasksTotal" or name == "TasksMin" then
			queueRender()
		end
	end)

	local function watchTask(child: Instance)
		child.AttributeChanged:Connect(queueRender)
		queueRender()
	end
	local function watchFolder(folder: Instance)
		folder.ChildAdded:Connect(watchTask)
		folder.ChildRemoved:Connect(queueRender)
		for _, child in folder:GetChildren() do
			watchTask(child)
		end
	end
	local folder = nightState:FindFirstChild("Tasks")
	if folder then
		watchFolder(folder)
	end
	nightState.ChildAdded:Connect(function(child: Instance)
		if child.Name == "Tasks" then
			watchFolder(child)
		end
	end)

	CollectionService:GetInstanceAddedSignal(TAG):Connect(function(part: Instance)
		task.spawn(attach, part)
	end)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(part: Instance)
		boards[part] = nil -- bị streaming gỡ hoặc bị xóa; tới lại thì dựng mới
	end)
	for _, part in CollectionService:GetTagged(TAG) do
		task.spawn(attach, part)
	end
end

return TaskBoard