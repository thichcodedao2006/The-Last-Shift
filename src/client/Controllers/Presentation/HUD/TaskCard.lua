--!strict
-- Controllers/Presentation/HUD/TaskCard (cụm K7 Trình bày, phía client) · module phụ, không phải controller
-- Thẻ "NEW TASK" giữa màn hình khi vừa nhận việc (Notebook gọi). Nền là giấy của bảng giao ca:
--   1. Thẻ giấy trồi lên từ dưới, phóng nhẹ (EnterSeconds), kèm âm UI_CardIn.
--   2. Giữ Hold giây: tên việc chữ viết tay, toà chữ máy đánh chữ đỏ (như sổ giao ca), bước đầu tiên.
--      Bấm phím / chuột bất kỳ thì bỏ qua phần giữ.
--   3. Thu nhỏ và bay vào nút sổ (R) ở mép phải (FlySeconds), kèm âm UI_CardToBook, rồi gọi onArrive
--      (Notebook cho nút nảy, hiện chấm cam và dòng nhắc "[R] Shift Log · [M] Map").
-- ScreenGui riêng "TaskCard", DisplayOrder 7: nằm trên bảng giao ca (6) vì bảng vẫn mở lúc nhận việc.
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Util = require(script.Parent.Util)

local TaskCard = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080)
local LOOK = {
	Width = 560, -- thẻ rộng bấy nhiêu; cao tự tính theo tỉ lệ 3 mảnh giấy
	-- Ảnh giấy của bảng giao ca (Presentation/TaskBoardUI LOOK): đầu tờ 780×188, một dòng 780×108, chân tờ 780×100
	Sheet = {
		TopImage = "rbxassetid://135371847140202",
		RowImage = "rbxassetid://123211978142578",
		BottomImage = "rbxassetid://83967703990005",
		TopRatio = 188 / 780,
		RowRatio = 108 / 780,
		BottomRatio = 100 / 780,
	},
	PadX = 44,
	Scale = 1,
	MinScale = 0.5,
	DisplayOrder = 7,
	Hold = 1.5, -- giây thẻ đứng giữa màn hình
	EnterSeconds = 0.42,
	EnterFromY = 60, -- trồi lên từ thấp hơn bấy nhiêu px
	EnterFrom = 0.92, -- và từ cỡ này lên 1
	FlySeconds = 0.55,
	FlyTo = 0.08, -- cỡ thẻ khi chạm nút sổ
	SkipAfter = 0.2, -- bấm sớm hơn bấy nhiêu giây sau khi hiện thì không tính (tránh cú bấm chọn việc)
	Ink = Color3.fromRGB(43, 34, 25),
	Red = Color3.fromRGB(142, 42, 34),
	Muted = Color3.fromRGB(122, 106, 85),
	HandFont = Font.new("rbxasset://fonts/families/PatrickHand.json"),
	PlaceFont = Font.new("rbxasset://fonts/families/SpecialElite.json"),
	-- Toạ độ y của chữ: Header tính từ đỉnh thẻ; Title, Place tính từ đầu dòng 1; First từ đầu dòng 2
	Header = { Text = "NEW TASK", Y = 18, H = 54, Size = 42, Sub = "Your task for this shift", SubY = 72, SubH = 30, SubSize = 22 },
	Title = { Y = 2, H = 46, Size = 42 },
	Place = { Y = 44, H = 30, Size = 26, Pin = Vector2.new(18, 23) },
	First = { Y = 14, H = 48, Size = 32, Prefix = "First:" },
	-- Có phòng của bước đầu: "First" nhích lên, phòng ghi ngay dưới bằng mực đỏ kèm ghim
	FirstWithRoom = { Y = 2, H = 38 },
	Room = { Y = 40, H = 28, Size = 24, Pin = Vector2.new(15, 19) }, -- dòng phụ: nhỏ hơn "First" (32)
	SoundIn = "UI_CardIn",
	SoundArrive = "UI_CardToBook",
}

export type Info = {
	title: string,
	place: string,
	first: string,
	where: string?, -- phòng của bước đầu
	pinImage: string?, -- ảnh ghim (nên là ghim trắng để tô màu đỏ)
}

local player = Players.LocalPlayer
local gui: ScreenGui? = nil
local current: Frame? = nil
local audio: any = nil

local function screenGui(): ScreenGui
	local g = gui
	if g and g.Parent then
		return g
	end
	local new = Instance.new("ScreenGui")
	new.Name = "TaskCard"
	new.IgnoreGuiInset = true
	new.ResetOnSpawn = false
	new.DisplayOrder = LOOK.DisplayOrder
	new.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	new.Parent = player:WaitForChild("PlayerGui")
	gui = new
	return new
end

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.TextYAlignment = Enum.TextYAlignment.Center
	t.TextColor3 = LOOK.Ink
	t.Interactable = false
	for k, v in props do
		(t :: any)[k] = v
	end
	t.Parent = parent
	return t
end

local function escape(s: string): string
	return (string.gsub(string.gsub(string.gsub(s, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"))
end

local function play(id: string)
	if audio and audio.Play2D then
		audio.Play2D(id)
	end
end

local function tweenAndWait(inst: Instance, seconds: number, style: Enum.EasingStyle, dir: Enum.EasingDirection, props: { [string]: any })
	local t = TweenService:Create(inst, TweenInfo.new(seconds, style, dir), props)
	t:Play()
	t.Completed:Wait()
end

-- Dựng thẻ ở cỡ thiết kế; UIScale k do người gọi đặt.
-- Nền là đúng 3 mảnh giấy của bảng giao ca (đầu tờ + 2 dòng + chân tờ) nên thẻ trông như một tờ xé từ bảng
local function buildCard(parent: Instance, info: Info): (Frame, UIScale)
	local w = LOOK.Width
	local s = LOOK.Sheet
	local topH, rowH, bottomH = w * s.TopRatio, w * s.RowRatio, w * s.BottomRatio
	local height = topH + rowH * 2 + bottomH

	local root = Instance.new("Frame")
	root.Name = "Card"
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Size = UDim2.fromOffset(w, height)
	root.BackgroundTransparency = 1
	root.Parent = parent
	local scale = Instance.new("UIScale")
	scale.Parent = root

	local function piece(id: string, y: number, h: number)
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.Image = id
		img.ScaleType = Enum.ScaleType.Stretch
		img.Position = UDim2.fromOffset(0, y)
		img.Size = UDim2.fromOffset(w, h)
		img.Interactable = false
		img.Parent = root
	end
	piece(s.TopImage, 0, topH)
	piece(s.RowImage, topH, rowH)
	piece(s.RowImage, topH + rowH, rowH)
	piece(s.BottomImage, topH + rowH * 2, bottomH)

	local pad = LOOK.PadX
	local width = w - pad * 2
	-- Đầu tờ: chữ to giữa như "SHIFT BOARD"
	local h = LOOK.Header
	label(root, {
		Text = h.Text,
		FontFace = LOOK.PlaceFont,
		TextSize = h.Size,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(pad, h.Y),
		Size = UDim2.fromOffset(width, h.H),
		ZIndex = 2,
	})
	label(root, {
		Text = h.Sub,
		FontFace = LOOK.HandFont,
		TextSize = h.SubSize,
		TextColor3 = LOOK.Muted,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(pad, h.SubY),
		Size = UDim2.fromOffset(width, h.SubH),
		ZIndex = 2,
	})

	-- Dòng 1: tên việc + toà (như một dòng trên bảng)
	local t = LOOK.Title
	local title = label(root, {
		Text = info.title,
		FontFace = LOOK.HandFont,
		TextSize = t.Size,
		TextScaled = true, -- tên dài thì co lại cho vừa một dòng
		Position = UDim2.fromOffset(pad, topH + t.Y),
		Size = UDim2.fromOffset(width, t.H),
		ZIndex = 2,
	})
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = t.Size
	limit.Parent = title

	local p = LOOK.Place
	local textX = pad
	if info.pinImage and info.pinImage ~= "" then
		local pin = Instance.new("ImageLabel")
		pin.BackgroundTransparency = 1
		pin.Image = info.pinImage
		pin.ImageColor3 = LOOK.Red
		pin.ScaleType = Enum.ScaleType.Fit
		pin.Position = UDim2.fromOffset(pad, topH + p.Y + (p.H - p.Pin.Y) / 2)
		pin.Size = UDim2.fromOffset(p.Pin.X, p.Pin.Y)
		pin.ZIndex = 2
		pin.Parent = root
		textX = pad + p.Pin.X + 8
	end
	label(root, {
		Text = string.upper(info.place),
		FontFace = LOOK.PlaceFont,
		TextSize = p.Size,
		TextColor3 = LOOK.Red,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(textX, topH + p.Y),
		Size = UDim2.fromOffset(width - (textX - pad), p.H),
		ZIndex = 2,
	})

	-- Dòng 2: bước đầu tiên
	if info.first ~= "" then
		local f = LOOK.First
		local where = info.where or ""
		local at = if where ~= "" then LOOK.FirstWithRoom else f
		label(root, {
			Text = `<font color="#{LOOK.Muted:ToHex()}">{f.Prefix}</font> {escape(info.first)}`,
			RichText = true,
			FontFace = LOOK.HandFont,
			TextSize = f.Size,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(pad, topH + rowH + at.Y),
			Size = UDim2.fromOffset(width, at.H),
			ZIndex = 2,
		})
		if where ~= "" then
			local r = LOOK.Room
			local x = pad
			if info.pinImage and info.pinImage ~= "" then
				local pin = Instance.new("ImageLabel")
				pin.BackgroundTransparency = 1
				pin.Image = info.pinImage
				pin.ImageColor3 = LOOK.Red
				pin.ScaleType = Enum.ScaleType.Fit
				pin.Position = UDim2.fromOffset(pad, topH + rowH + r.Y + (r.H - r.Pin.Y) / 2)
				pin.Size = UDim2.fromOffset(r.Pin.X, r.Pin.Y)
				pin.ZIndex = 2
				pin.Parent = root
				x = pad + r.Pin.X + 8
			end
			local room = label(root, {
				Text = where,
				FontFace = LOOK.HandFont,
				TextSize = r.Size,
				TextScaled = true, -- nhiều phòng thì co lại cho vừa một dòng
				TextColor3 = LOOK.Red,
				Position = UDim2.fromOffset(x, topH + rowH + r.Y),
				Size = UDim2.fromOffset(width - (x - pad), r.H),
				ZIndex = 2,
			})
			local roomLimit = Instance.new("UITextSizeConstraint")
			roomLimit.MaxTextSize = r.Size
			roomLimit.Parent = room
		end
	end
	return root, scale
end

-- Thẻ đang bay dở thì huỷ (nhận việc mới liên tiếp)
local function clear()
	local c = current
	if c then
		c:Destroy()
		current = nil
	end
end

function TaskCard.SetAudio(controller: any)
	audio = controller
end

-- Hiện thẻ rồi bay vào target (nút sổ). onArrive gọi khi thẻ chạm nút (hoặc ngay nếu không có target)
function TaskCard.Show(info: Info, target: GuiObject?, onArrive: (() -> ())?)
	clear()
	local camera = workspace.CurrentCamera
	local view = if camera then camera.ViewportSize else Vector2.new(1920, 1080)
	local fit = math.min(view.X / Util.DesignSize.X, view.Y / Util.DesignSize.Y)
	local k = math.clamp(fit, LOOK.MinScale, Util.MaxScale) * LOOK.Scale

	local root, scale = buildCard(screenGui(), info)
	current = root
	local center = view / 2
	root.Position = UDim2.fromOffset(center.X, center.Y + LOOK.EnterFromY * k)
	scale.Scale = k * LOOK.EnterFrom

	task.spawn(function()
		play(LOOK.SoundIn)
		local shownAt = os.clock()
		TweenService:Create(root, TweenInfo.new(LOOK.EnterSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(center.X, center.Y),
		}):Play()
		TweenService:Create(scale, TweenInfo.new(LOOK.EnterSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = k }):Play()

		-- Giữ Hold giây, bấm phím / chuột thì đi luôn
		local skipped = false
		local conn = UserInputService.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if os.clock() - shownAt >= LOOK.SkipAfter
				and (kind == Enum.UserInputType.Keyboard or kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch)
			then
				skipped = true
			end
		end)
		local untilTime = shownAt + LOOK.EnterSeconds + LOOK.Hold
		while os.clock() < untilTime and not skipped and current == root do
			task.wait()
		end
		conn:Disconnect()
		if current ~= root then
			return -- đã có thẻ mới thay chỗ
		end

		-- Bay vào nút sổ
		if target and target.Visible and target.AbsoluteSize.X > 0 then
			local goal = target.AbsolutePosition + target.AbsoluteSize / 2
			TweenService:Create(root, TweenInfo.new(LOOK.FlySeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Position = UDim2.fromOffset(goal.X, goal.Y),
			}):Play()
			tweenAndWait(scale, LOOK.FlySeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In, { Scale = k * LOOK.FlyTo })
		end
		if current == root then
			clear()
		end
		play(LOOK.SoundArrive)
		if onArrive then
			onArrive()
		end
	end)
end

return TaskCard
