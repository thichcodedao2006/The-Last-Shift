--!strict
-- Controllers/Presentation/TaskBoardUI (cụm K7 Trình bày, phía client)
-- Bảng giao ca ở nhà bảo vệ 41: giữ E vào bảng (server gửi OpenTaskBoard) thì mở UI giữa màn hình để chọn việc.
--   Bảng gỗ cố định (đủ chỗ cho MaxTasks việc), ghim 2 tờ giấy cạnh nhau: tờ trái nửa đầu danh sách (làm tròn lên),
--   tờ phải nửa sau; số thứ tự chạy liền 1 → n. Hai tờ cao bằng nhau, dài ra theo số việc: đầu tờ + n mảnh dòng
--   (mỗi việc một mảnh) + chân tờ, nên giấy dài mà texture không bị kéo.
--   Mỗi dòng chỉ có tên việc và nơi làm. Bên phải: "CÒN TRỐNG" · tên người nhận + "đã nhận" (dòng mờ) ·
--   tên mình + "việc của bạn" (khoanh đỏ) · tên người làm + "đã xong" (gạch ngang).
--   Bấm việc còn trống là nhận ngay (gửi ClaimTask, server kiểm). Đang cầm việc chưa xong thì dòng nháy đỏ.
--   Mẩu giấy dưới bảng ghi trạng thái. Đóng: Q, hoặc đi lại.
-- Đọc NightState.Tasks/<mã> (Title, Building, Order, Done, Owner, OwnerId) và Player.ActiveTask (do server Night/TaskClaim ghi).
-- Bản thử: khi NightState chưa có việc nào (map thiếu TaskNode…) bảng tự hiện 7 việc Đêm 1 mẫu, nhận việc chỉ ở client.
-- Lệnh chat /bang mở/đóng bảng, /bang xong (xong việc của mình trong bản thử), /bang moi (làm mới bản thử).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")

local Defs = require(ReplicatedStorage.Shared.Defs)
local BuildingNames = require(script.Parent.HUD.BuildingNames) -- tên toà hiển thị (tiếng Anh)
local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(script.Parent.HUD.Util)

local plainFrame = Util.plainFrame
local tween = Util.tween

local TaskBoardUI = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	BoardImage = "rbxassetid://129346725612092", -- tb_board 1000×740
	TopImage = "rbxassetid://135371847140202", -- tb_sheet_top 780×188 (đầu tờ, 2 đinh ghim, vạch kẻ)
	RowImage = "rbxassetid://123211978142578", -- tb_sheet_row 780×108 (một dòng, xếp chồng)
	BottomImage = "rbxassetid://83967703990005", -- tb_sheet_bottom 780×100 (chân tờ, băng keo)
	RingImage = "rbxassetid://101147516042913", -- tb_spin: vòng khoanh đỏ quanh việc của mình
	NoteImage = "rbxassetid://102366660338985", -- tb_note 600×80, 9-slice ngang
	PinImage = "rbxassetid://107684919814650", -- nb_pin (dùng lại của sổ giao ca)
	Size = Vector2.new(1000, 740),
	MinScale = 0.45,
	Scale = 1.1, -- 1080p: bảng khoảng 1100×815 px
	MaxTasks = 16, -- bảng gỗ đủ chỗ cho bấy nhiêu việc
	MinRows = 3, -- tờ giấy không ngắn hơn bấy nhiêu dòng
	-- W, Gap: bề rộng hiển thị mỗi tờ và khe giữa 2 tờ (2W + Gap ≤ 1000, chừa mép gỗ).
	-- TextScale: phóng cả nội dung tờ (chữ, dòng, ghim, vòng khoanh) bấy nhiêu lần; tờ cao lên theo.
	--   Nhiều việc quá thì tự thu nhỏ lại cho tờ không đè dòng nhắc (Note.Y).
	-- Top, Row, Bottom: chiều cao đầu tờ / một dòng / chân tờ trước khi phóng
	-- Cột trạng thái bên phải của dòng đã có người nhận: tên người (co lại nếu dài) và chữ "your task" / "taken" / "done"
	Status = { Width = 110, NameSize = 25, LabelSize = 21, LabelTransparency = 0.25 },
	Sheet = { W = 450, Gap = 36, Y = 40, Top = 94, Row = 54, Bottom = 50, TextScale = 1.4 },
	-- Chân tờ: nếu frame tb_sheet_bottom rộng hơn tờ giấy (vd băng keo thò ra ngoài) thì chỉnh 2 số này cho mép giấy khớp
	BottomX = 0, -- lệch trái (px hiển thị, âm = sang trái)
	BottomW = 450, -- bề rộng hiển thị của ảnh chân tờ (= Sheet.W)
	Note = { Y = 650, H = 58, W = 640, Slice = Rect.new(100, 0, 500, 80) }, -- cao hơn để chữ dòng nhắc to (30)
	TitleFont = Font.new("rbxasset://fonts/families/SpecialElite.json"),
	HandFont = Font.new("rbxasset://fonts/families/PatrickHand.json"),
	Ink = Color3.fromRGB(43, 34, 25),
	RedInk = Color3.fromRGB(142, 42, 34),
	BlueInk = Color3.fromRGB(31, 53, 80),
	GreenInk = Color3.fromRGB(61, 90, 42),
	TakenTransparency = 0.6,
	Hover = Color3.fromRGB(255, 245, 210),
	Flash = Color3.fromRGB(255, 74, 58),
	Demo = false,
	-- Điện thoại: bảng co cho nằm trọn vùng an toàn, nút CLOSE to, luôn rõ (không có phím Q)
	Phone = { Margin = 6, CloseSize = Vector2.new(150, 78), CloseText = 34, CloseColor = Color3.fromRGB(150, 40, 32) },
	Close = { W = 150, H = 40, TextSize = 24, ShowSeconds = 2.5, FadedTransparency = 0.45 }, -- nút [Q] Close góc dưới phải
}

type Row = { id: string, title: string, place: string, order: number, done: boolean, owner: string, ownerId: number, locked: boolean, lockedBy: string }

local player = Players.LocalPlayer
local gui: ScreenGui
local holder: Frame
local sheets: { Frame } = {}
local note: ImageLabel
local noteText: TextLabel
local modal: TextButton
local closeButton: TextButton -- [Q] Close góc dưới phải: bấm chuột cũng đóng
local closeTexts: { TextLabel } = {}
local closeStroke: UIStroke
local closeFade = 0 -- lần mở bảng hiện tại, để lệnh làm mờ của lần mở cũ thôi chạy
local input: any = nil
local cursor: any = nil
local audio: any = nil
-- Vừa nhận việc: lần vẽ đầu có vòng khoanh thì vòng mực và tên mình hiện dần từ trái sang (ClaimFx)
local claimFx: { id: string, at: number, played: boolean }? = nil
local nightState: Instance? = nil
local scaled: { Util.ScaledItem } = {}
local humanoid: Humanoid? = nil

local isOpen = false
local dirty = true
local warnUntil = 0
local demoRows: { Row }? = nil -- /bang khi chưa có việc thật

local function text(value: any): string
	return if typeof(value) == "string" then value else ""
end

-- Hiện dần từ trái sang phải (như nét mực đang vẽ): gradient trong suốt trượt qua rồi tự dọn
local function reveal(obj: GuiObject, seconds: number, delay: number)
	local g = Instance.new("UIGradient")
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(0.501, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	g.Offset = Vector2.new(-0.5, 0)
	g.Parent = obj
	local t = TweenService:Create(g, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, delay), {
		Offset = Vector2.new(0.52, 0),
	})
	t.Completed:Connect(function()
		g:Destroy()
	end)
	t:Play()
end

-- Việc này vừa được mình nhận (trong ClaimFxWindow giây) và chưa chạy hiệu ứng
local function freshClaim(id: string): boolean
	local fx = claimFx
	return fx ~= nil and fx.id == id and not fx.played and os.clock() - fx.at < 2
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

local function demoList(): { Row }
	local list: { Row } = {}
	local keys = (Defs.NightTemplates :: any)[1] or {}
	for i, key in keys :: { string } do
		local template = (Defs.TaskTemplates :: any)[key]
		table.insert(list, {
			id = "demo_" .. key,
			title = if template then template.Title else key,
			place = buildingName(if template and template.Buildings then template.Buildings[1] else ""),
			order = i,
			done = false,
			owner = if i == 2 then "Hung" else "",
			ownerId = if i == 2 then -1 else 0,
			locked = false,
			lockedBy = "",
		})
	end
	return list
end

local function readRows(): { Row }
	local folder = tasksFolder()
	local rows: { Row } = {}
	if folder and #folder:GetChildren() > 0 then
		for _, child in folder:GetChildren() do
			local title = text(child:GetAttribute("Title"))
			local order = child:GetAttribute("Order")
			local ownerId = child:GetAttribute("OwnerId")
			table.insert(rows, {
				id = child.Name,
				title = if title ~= "" then title else child.Name,
				place = buildingName(text(child:GetAttribute("Building"))),
				order = if typeof(order) == "number" then order else 0,
				done = child:GetAttribute("Done") == true,
				owner = text(child:GetAttribute("Owner")),
				ownerId = if typeof(ownerId) == "number" then ownerId else 0,
				locked = child:GetAttribute("Locked") == true,
				lockedBy = text(child:GetAttribute("LockedBy")),
			})
		end
		table.sort(rows, function(a, b)
			if a.order ~= b.order then
				return a.order < b.order
			end
			return a.id < b.id
		end)
		return rows
	end
	-- Đêm chưa có việc thật (map chưa có TaskNode hoặc TaskPicker chưa bốc): bản thử hiện 7 việc Đêm 1 mẫu
	if LOOK.Demo then
		demoRows = demoRows or demoList()
		return demoRows :: { Row }
	end
	return rows
end

local function myActive(rows: { Row }): Row?
	if demoRows and rows == demoRows then
		for _, r in rows do
			if r.ownerId == player.UserId and not r.done then
				return r
			end
		end
		for _, r in rows do
			if r.ownerId == player.UserId then
				return r
			end
		end
		return nil
	end
	local id = text(player:GetAttribute("ActiveTask"))
	for _, r in rows do
		if r.id == id then
			return r
		end
	end
	return nil
end

local function newLabel(parent: Instance, props: { [string]: any }): TextLabel
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.TextColor3 = LOOK.Ink
	t.FontFace = LOOK.HandFont
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.TextTruncate = Enum.TextTruncate.AtEnd
	t.Interactable = false
	for k, v in props do
		(t :: any)[k] = v
	end
	t.Parent = parent
	return t
end

local function newImage(parent: Instance, id: string, position: Vector2, size: Vector2): ImageLabel
	local img = Instance.new("ImageLabel")
	img.BackgroundTransparency = 1
	img.Image = id
	img.ScaleType = Enum.ScaleType.Stretch
	img.Position = UDim2.fromOffset(position.X, position.Y)
	img.Size = UDim2.fromOffset(size.X, size.Y)
	img.Interactable = false
	img.Parent = parent
	return img
end

local function claim(r: Row, rowButton: TextButton)
	local rows = readRows()
	local mine = myActive(rows)
	if mine and not mine.done then
		-- đang cầm việc chưa xong: dòng nháy đỏ
		rowButton.BackgroundColor3 = LOOK.Flash
		rowButton.BackgroundTransparency = 0.7
		tween(rowButton, 0.6, { BackgroundTransparency = 1 })
		warnUntil = os.clock() + 1.6
		dirty = true
		return
	end
	if demoRows and rows == demoRows then
		r.owner = player.DisplayName
		r.ownerId = player.UserId
		claimFx = { id = r.id, at = os.clock(), played = false }
		dirty = true
		return
	end
	Net.Fire("ClaimTask", r.id)
end

-- Vẽ một tờ giấy: đầu tờ, n mảnh dòng, chân tờ; trả về chiều cao
local function drawSheet(outer: Frame, list: { Row }, offset: number, rowCount: number, isFirst: boolean, busy: boolean)
	outer:ClearAllChildren()
	local look = LOOK.Sheet
	local h = look.Top + rowCount * look.Row + look.Bottom
	-- Phóng nội dung: vẽ ở cỡ thiết kế (rộng W / k) trong một khung có UIScale k, tờ hiển thị rộng đúng W.
	-- Tờ cao quá chỗ trống phía trên dòng nhắc thì giảm k cho vừa
	local room = LOOK.Note.Y - 12 - look.Y
	local k = math.max(0.5, math.min(look.TextScale or 1, room / h))
	outer.Size = UDim2.fromOffset(look.W, h * k)
	local sheet = plainFrame("Inner", Vector2.new(look.W / k, h), Vector2.zero, outer)
	local scale = Instance.new("UIScale")
	scale.Scale = k
	scale.Parent = sheet
	local s = { W = look.W / k, Top = look.Top, Row = look.Row, Bottom = look.Bottom }
	newImage(sheet, LOOK.TopImage, Vector2.zero, Vector2.new(s.W, s.Top))
	for i = 1, rowCount do
		newImage(sheet, LOOK.RowImage, Vector2.new(0, s.Top + (i - 1) * s.Row), Vector2.new(s.W, s.Row))
	end
	newImage(sheet, LOOK.BottomImage, Vector2.new(LOOK.BottomX / k, s.Top + rowCount * s.Row), Vector2.new(LOOK.BottomW / k, s.Bottom))

	newLabel(sheet, {
		Text = if isFirst then "SHIFT BOARD" else "(CONTINUED)",
		FontFace = LOOK.TitleFont,
		TextSize = 30,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(20, 14),
		Size = UDim2.fromOffset(s.W - 40, 38),
		ZIndex = 2,
	})
	if isFirst then
		newLabel(sheet, {
			Text = "One task each · finish it before taking another",
			FontFace = LOOK.TitleFont,
			TextSize = 15,
			TextTransparency = 0.3,
			TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.fromOffset(20, 52),
			Size = UDim2.fromOffset(s.W - 40, 20),
			ZIndex = 2,
		})
	end

	for k, r in list do
		local y = s.Top + (k - 1) * s.Row
		local mine = r.ownerId == player.UserId and r.ownerId ~= 0
		local taken = r.owner ~= "" and not mine and not r.done
		local free = r.owner == "" and not r.done and not r.locked
		local fade = if r.done or taken or r.locked then LOOK.TakenTransparency else 0

		local button = Instance.new("TextButton")
		button.Name = "Row" .. (offset + k)
		button.Text = ""
		button.AutoButtonColor = false
		button.BackgroundColor3 = LOOK.Hover
		button.BackgroundTransparency = 1
		button.BorderSizePixel = 0
		button.Position = UDim2.fromOffset(18, y)
		button.Size = UDim2.fromOffset(s.W - 36, s.Row - 3)
		button.ZIndex = 2
		button.Parent = sheet
		if free then
			button.MouseEnter:Connect(function()
				if not busy then
					button.BackgroundTransparency = 0.55
				end
			end)
			button.MouseLeave:Connect(function()
				button.BackgroundTransparency = 1
			end)
			button.Activated:Connect(function()
				claim(r, button)
			end)
		end

		if mine and not r.done then
			local ring = newImage(sheet, LOOK.RingImage, Vector2.new(16, y + 4), Vector2.new(s.W - 36 - 100, s.Row - 8))
			ring.ZIndex = 4
			if freshClaim(r.id) then
				reveal(ring, 0.45, 0)
				if audio and audio.Play2D then
					audio.Play2D("UI_TaskScribble")
				end
			end
		end
		newLabel(sheet, {
			Text = string.format("%d.", offset + k),
			FontFace = LOOK.TitleFont,
			TextSize = 20,
			TextTransparency = math.max(fade, 0.3),
			Position = UDim2.fromOffset(24, y + 12),
			Size = UDim2.fromOffset(34, 28),
			ZIndex = 3,
		})
		local title = newLabel(sheet, {
			Text = r.title,
			TextSize = 27,
			TextTransparency = fade,
			Position = UDim2.fromOffset(58, y + 1),
			Size = UDim2.fromOffset(s.W - 58 - 118, 30),
			ZIndex = 3,
		})
		if r.done then
			-- gạch ngang việc đã xong
			local strike = plainFrame("Strike", Vector2.new(0, 2), Vector2.new(58, y + 17), sheet)
			strike.BackgroundTransparency = 0.4
			strike.BackgroundColor3 = LOOK.Ink
			strike.ZIndex = 4
			local function fit()
				local design, screen = title.Size.X.Offset, title.AbsoluteSize.X
				local k2 = if design > 0 and screen > 0 then screen / design else 1
				strike.Size = UDim2.fromOffset(math.min(title.TextBounds.X / k2, design), 2)
			end
			fit()
			title:GetPropertyChangedSignal("TextBounds"):Connect(fit)
		end
		newImage(sheet, LOOK.PinImage, Vector2.new(58, y + 33), Vector2.new(12, 15)).ImageTransparency = fade
		-- Nơi làm: dòng phụ, nhỏ hơn tên việc (27); việc của mình thì mực đỏ. Tên dài thì co chữ cho vừa, không bị cắt "…"
		local placeW = s.W - 74 - 118
		local placeSize = math.clamp(math.floor(placeW / (0.45 * math.max(1, utf8.len(r.place) or #r.place))), 15, 20)
		newLabel(sheet, {
			Text = r.place,
			TextSize = placeSize,
			TextColor3 = if mine and not r.done then LOOK.RedInk else LOOK.Ink,
			TextTransparency = math.max(fade, 0.05),
			Position = UDim2.fromOffset(74, y + 30),
			Size = UDim2.fromOffset(placeW, 22),
			ZIndex = 3,
		})

		-- cột trạng thái bên phải
		local right = s.W - 26
		if r.locked and r.owner == "" and not r.done then
			newLabel(sheet, {
				Text = "LOCKED",
				FontFace = LOOK.TitleFont,
				TextSize = 15,
				TextTransparency = 0.35,
				TextXAlignment = Enum.TextXAlignment.Right,
				Position = UDim2.fromOffset(right - 110, y + 8),
				Size = UDim2.fromOffset(110, 20),
				ZIndex = 3,
			})
			newLabel(sheet, {
				Text = if r.lockedBy ~= "" then "after " .. r.lockedBy else "",
				TextSize = 14,
				TextTransparency = 0.45,
				TextXAlignment = Enum.TextXAlignment.Right,
				Position = UDim2.fromOffset(right - 150, y + 30),
				Size = UDim2.fromOffset(150, 18),
				ZIndex = 3,
			})
		elseif free then
			newLabel(sheet, {
				Text = "OPEN",
				FontFace = LOOK.TitleFont,
				TextSize = 15,
				TextTransparency = if busy then 0.65 else 0.35,
				TextXAlignment = Enum.TextXAlignment.Right,
				Position = UDim2.fromOffset(right - 110, y + 15),
				Size = UDim2.fromOffset(110, 22),
				ZIndex = 3,
			})
		else
			local st = LOOK.Status
			local nameColor = if r.done then LOOK.GreenInk elseif mine then LOOK.RedInk else LOOK.BlueInk
			-- Tên dài thì co chữ cho vừa cột (chữ viết tay rộng khoảng 0,45 cỡ chữ mỗi ký tự)
			local nameSize = math.min(st.NameSize, math.floor(st.Width / (0.45 * math.max(1, utf8.len(r.owner) or #r.owner))))
			local nameLabel = newLabel(sheet, {
				Text = r.owner,
				TextSize = nameSize,
				TextColor3 = nameColor,
				TextXAlignment = Enum.TextXAlignment.Right,
				Rotation = -4,
				Position = UDim2.fromOffset(right - st.Width, y + 1),
				Size = UDim2.fromOffset(st.Width, 30),
				ZIndex = 3,
			})
			if mine and freshClaim(r.id) then
				reveal(nameLabel, 0.5, 0.25)
				local fx = claimFx
				if fx then
					fx.played = true -- vẽ lại bảng sau đó thì hiện ngay, không chạy lại
				end
			end
			newLabel(sheet, {
				Text = if r.done then "done" elseif mine then "your task" else "taken",
				TextSize = st.LabelSize,
				TextColor3 = if mine and not r.done then LOOK.RedInk else LOOK.Ink,
				TextTransparency = st.LabelTransparency,
				TextXAlignment = Enum.TextXAlignment.Right,
				Position = UDim2.fromOffset(right - st.Width, y + 29),
				Size = UDim2.fromOffset(st.Width, 22),
				ZIndex = 3,
			})
		end
	end
end

local function render()
	dirty = false
	local rows = readRows()
	local mine = myActive(rows)
	local busy = mine ~= nil and not mine.done
	local left = math.ceil(#rows / 2)
	local parts = { {}, {} } :: { { Row } }
	for i, r in rows do
		table.insert(parts[if i <= left then 1 else 2], r)
	end
	local rowCount = math.clamp(math.max(#parts[1], #parts[2]), LOOK.MinRows, math.ceil(LOOK.MaxTasks / 2))
	drawSheet(sheets[1], parts[1], 0, rowCount, true, busy)
	drawSheet(sheets[2], parts[2], left, rowCount, false, busy)

	local message
	if os.clock() < warnUntil and mine then
		message = `Finish <b>{mine.title}</b> before taking a new task.`
	elseif busy and mine then
		message = `Your task: <b>{mine.title}</b>. Finish it to take a new one.`
	elseif mine and mine.done then
		message = `<b>{mine.title}</b> done. Pick your next task.`
	elseif #rows == 0 then
		message = "No tasks assigned yet."
	elseif demoRows and rows == demoRows and not (busy or (mine and mine.done)) then
		message = "Demo: no real tasks tonight, showing sample tasks."
	else
		local anyFree = false
		for _, r in rows do
			anyFree = anyFree or (r.owner == "" and not r.done and not r.locked)
		end
		message = if anyFree then "Pick an open task." else "No open tasks left."
	end
	noteText.Text = message
	noteText.TextColor3 = if busy or os.clock() < warnUntil then LOOK.RedInk else LOOK.Ink
end

local function setOpen(open: boolean)
	if isOpen == open then
		return
	end
	isOpen = open
	modal.Modal = open -- góc nhìn thứ nhất khoá chuột; Modal thả chuột ra để bấm chọn việc
	if cursor then
		cursor.Set("TaskBoard", open)
	end
	if Util.isPhone() then
		-- Thanh menu Roblox đè lên tiêu đề bảng: ẩn trong lúc xem, đóng bảng thì hiện lại
		pcall(function()
			StarterGui:SetCore("TopbarEnabled", not open)
		end)
	end
	if open then
		render()
		holder.Visible = true
		local content = holder:FindFirstChild("Content") :: Frame
		content.Position = UDim2.fromOffset(0, 24)
		tween(content, 0.2, { Position = UDim2.fromOffset(0, 0) }, 0, Enum.EasingStyle.Back)
		-- Nút đóng hiện rõ lúc mở rồi mờ dần (không chiếm mắt suốt lúc đọc bảng)
		closeFade += 1
		local fade = closeFade
		for _, t in closeTexts do
			t.TextTransparency = 0
		end
		closeStroke.Transparency = 0.2
		task.delay(LOOK.Close.ShowSeconds, function()
			if fade ~= closeFade or not isOpen then
				return
			end
			for _, t in closeTexts do
				tween(t, 0.6, { TextTransparency = LOOK.Close.FadedTransparency })
			end
			tween(closeStroke, 0.6, { Transparency = 0.7 })
		end)
	else
		holder.Visible = false
	end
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
		if Util.isTouch() then
			-- gui.AbsoluteSize là vùng an toàn (đã trừ tai thỏ, thanh vuốt), nhỏ hơn ViewportSize
			local safe = if gui.AbsoluteSize.Y > 0 then gui.AbsoluteSize else view
			local pad = LOOK.Phone.Margin * 2
			k = math.min(k, (safe.X - pad) / LOOK.Size.X, (safe.Y - pad) / LOOK.Size.Y)
		end
		item.scale.Scale = k
		item.frame.Position = UDim2.new(item.screenPoint.X, item.offset.X * k, item.screenPoint.Y, item.offset.Y * k)
	end
end

local function build()
	local look = LOOK
	gui = Instance.new("ScreenGui")
	gui.Name = "TaskBoardUI"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 6
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	holder = plainFrame("Board", look.Size, Vector2.zero, gui)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Visible = false
	local s = Instance.new("UIScale")
	s.Parent = holder
	table.insert(scaled, { frame = holder, scale = s, screenPoint = Vector2.new(0.5, 0.5), offset = Vector2.zero, minScale = look.MinScale, size = look.Scale })

	local content = plainFrame("Content", look.Size, Vector2.zero, holder)
	modal = Instance.new("TextButton")
	modal.Name = "ModalArea"
	modal.Text = ""
	modal.AutoButtonColor = false
	modal.BackgroundTransparency = 1
	modal.Size = UDim2.fromScale(1, 1)
	modal.ZIndex = 0
	modal.Parent = content
	newImage(content, look.BoardImage, Vector2.zero, look.Size)

	local sw = look.Sheet
	local side = (look.Size.X - sw.W * 2 - sw.Gap) / 2
	for k = 1, 2 do
		local sheet = plainFrame("Sheet" .. k, Vector2.new(sw.W, 400), Vector2.new(side + (k - 1) * (sw.W + sw.Gap), sw.Y), content)
		sheet.ZIndex = 2
		sheets[k] = sheet
	end

	local n = look.Note
	note = newImage(content, look.NoteImage, Vector2.new((look.Size.X - n.W) / 2, n.Y), Vector2.new(n.W, n.H))
	note.ScaleType = Enum.ScaleType.Slice
	note.SliceCenter = n.Slice
	note.SliceScale = 0.5
	note.ZIndex = 3
	noteText = newLabel(note, {
		Text = "",
		TextSize = 30,
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(40, 4),
		Size = UDim2.fromOffset(n.W - 60, n.H - 4),
		ZIndex = 4,
	})
	-- Nút đóng: phím Q trong khung + chữ Close; bấm chuột vào cũng đóng (góp ý 11/12 #31, #35)
	local c = look.Close
	closeButton = Instance.new("TextButton")
	closeButton.Name = "CloseButton"
	closeButton.Text = ""
	closeButton.AutoButtonColor = false
	closeButton.BackgroundTransparency = 1
	closeButton.AnchorPoint = Vector2.new(1, 1)
	closeButton.Position = UDim2.fromOffset(look.Size.X - 24, look.Size.Y - 14)
	closeButton.Size = UDim2.fromOffset(c.W, c.H)
	closeButton.ZIndex = 5
	closeButton.Parent = content
	local chip = Instance.new("Frame")
	chip.Name = "Key"
	chip.BackgroundColor3 = Color3.new(0, 0, 0)
	chip.BackgroundTransparency = 0.45
	chip.Size = UDim2.fromOffset(c.H, c.H)
	chip.ZIndex = 5
	chip.Parent = closeButton
	local chipCorner = Instance.new("UICorner")
	chipCorner.CornerRadius = UDim.new(0, 6)
	chipCorner.Parent = chip
	closeStroke = Instance.new("UIStroke")
	closeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	closeStroke.Color = Color3.fromRGB(241, 241, 238)
	closeStroke.Thickness = 2
	closeStroke.Transparency = 0.2
	closeStroke.Parent = chip
	local font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold)
	table.insert(closeTexts, newLabel(chip, {
		Text = "Q",
		FontFace = font,
		TextSize = c.TextSize,
		TextColor3 = Color3.fromRGB(241, 241, 238),
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 6,
	}))
	table.insert(closeTexts, newLabel(closeButton, {
		Text = "Close",
		FontFace = font,
		TextSize = c.TextSize,
		TextColor3 = Color3.fromRGB(241, 241, 238),
		TextStrokeTransparency = 0.6,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(c.H + 10, 0),
		Size = UDim2.fromOffset(c.W - c.H - 10, c.H),
		ZIndex = 6,
	}))
	if Util.isPhone() then
		local p = look.Phone
		chip.Visible = false
		closeTexts[2].Visible = false
		closeButton.Size = UDim2.fromOffset(p.CloseSize.X, p.CloseSize.Y)
		closeButton.Position = UDim2.fromOffset(look.Size.X - 16, look.Size.Y - 14)
		closeButton.BackgroundColor3 = p.CloseColor
		closeButton.BackgroundTransparency = 0
		closeButton.FontFace = font
		closeButton.TextSize = p.CloseText
		closeButton.TextColor3 = Color3.fromRGB(241, 241, 238)
		closeButton.Text = "CLOSE"
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 14)
		corner.Parent = closeButton
	end
	closeButton.MouseEnter:Connect(function()
		for _, t in closeTexts do
			t.TextTransparency = 0
		end
		closeStroke.Transparency = 0.2
	end)
	closeButton.Activated:Connect(function()
		setOpen(false)
	end)
end


local function watch(folder: Instance)
	local function hook(row: Instance)
		row.AttributeChanged:Connect(function()
			dirty = true
		end)
	end
	for _, row in folder:GetChildren() do
		hook(row)
	end
	folder.ChildAdded:Connect(function(row)
		hook(row)
		dirty = true
	end)
	folder.ChildRemoved:Connect(function()
		dirty = true
	end)
end

function TaskBoardUI.Init(controllers: { [string]: any })
	input = controllers.Input
	cursor = controllers.Cursor
	audio = controllers.Audio
	build()
end

function TaskBoardUI.Start()
	gui.Parent = player:WaitForChild("PlayerGui")
	updateScale()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateScale)

	Net.OnClient("OpenTaskBoard", function()
		setOpen(true)
	end)
	if input then
		input.Pressed:Connect(function(action: string)
			if action == "MinigameExit" then
				setOpen(false)
			end
		end)
	end
	player:GetAttributeChangedSignal("ActiveTask"):Connect(function()
		local id = text(player:GetAttribute("ActiveTask"))
		if id ~= "" then
			claimFx = { id = id, at = os.clock(), played = false }
		end
		dirty = true
	end)

	local function trackHumanoid(character: Model?)
		humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	end
	trackHumanoid(player.Character)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Humanoid", 5)
		trackHumanoid(character)
	end)

	task.spawn(function()
		local state = ReplicatedStorage:WaitForChild("NightState")
		nightState = state
		local folder = state:FindFirstChild("Tasks")
		if folder then
			watch(folder)
		end
		state.ChildAdded:Connect(function(child)
			if child.Name == "Tasks" then
				watch(child)
				dirty = true
			end
		end)
	end)

	local wasWarning = false
	RunService.RenderStepped:Connect(function()
		if not isOpen then
			return
		end
		local h = humanoid
		if h and h.MoveDirection.Magnitude > 0.1 then
			setOpen(false) -- đi lại thì đóng bảng
			return
		end
		local warning = os.clock() < warnUntil
		if dirty or warning ~= wasWarning then
			wasWarning = warning
			render()
		end
	end)

	if LOOK.Demo then
		local command = Instance.new("TextChatCommand")
		command.Name = "TaskBoardDemoCommand"
		command.PrimaryAlias = "/bang"
		command.Triggered:Connect(function(_source: TextSource, message: string)
			local arg = string.lower(string.match(message, "^%S+%s+(%S+)") or "")
			local folder = tasksFolder()
			local hasReal = folder ~= nil and #folder:GetChildren() > 0
			if not hasReal and (demoRows == nil or arg == "moi") then
				demoRows = demoList()
			end
			if arg == "xong" and demoRows then
				-- bản thử: xong việc của mình
				for _, r in demoRows do
					if r.ownerId == player.UserId then
						r.done = true
					end
				end
			end
			dirty = true
			setOpen(not isOpen or arg ~= "")
		end)
		command.Parent = TextChatService
	end
end

return TaskBoardUI
