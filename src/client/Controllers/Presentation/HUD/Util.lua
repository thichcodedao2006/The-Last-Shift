--!strict
-- Controllers/Presentation/HUD/Util (cụm K7 Trình bày, phía client)
-- Hàm và thông số dùng chung cho các phần của HUD.
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Util = {}

-- Khung thiết kế trong Figma; mọi px trong LOOK của từng phần tính theo khung này
Util.DesignSize = Vector2.new(1920, 1080)
Util.MinScale = 0.35 -- cỡ nhỏ nhất trên điện thoại
Util.MaxScale = 1.4

-- Ngữ cảnh HUD/init.lua truyền cho từng phần
-- size: hệ số phóng riêng của phần đó (1 = đúng cỡ thiết kế), nhân vào cả kích thước lẫn khoảng cách tới mép
export type ScaledItem = { frame: Frame, scale: UIScale, screenPoint: Vector2, offset: Vector2, minScale: number, size: number? }
export type Context = {
	gui: ScreenGui,
	controllers: { [string]: any },
	nightState: Instance?, -- có từ Start
	addScaled: (item: ScaledItem) -> (),
}

function Util.corner(parent: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

function Util.plainFrame(name: string, size: Vector2, position: Vector2, parent: Instance): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = UDim2.fromOffset(size.X, size.Y)
	f.Position = UDim2.fromOffset(position.X, position.Y)
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

function Util.tween(inst: Instance, seconds: number, props: { [string]: any }, delay: number?, style: Enum.EasingStyle?)
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, delay or 0)
	local t = TweenService:Create(inst, info, props)
	t:Play()
	return t
end

-- Tiến dần tới giá trị đích, mượt theo thời gian khung hình
function Util.approach(current: number, goal: number, speed: number, dt: number): number
	return current + (goal - current) * math.min(1, dt * speed)
end

-- Vẽ digit cho đồng hồ LED. Thanh nào sáng cho từng chữ số 0–9
--   a
-- f   b
--   g
-- e   c
--   d
Util.DIGIT_SEGMENTS = { [0] = "abcdef", "bc", "abdeg", "abcdg", "bcfg", "acdfg", "acdefg", "abc", "abcdefg", "abcdfg" }

-- Màn cảm ứng: hiện nút bấm trên HUD và mini game (cùng điều kiện với Player/MobileButtons)
function Util.isTouch(): boolean
	return UserInputService.TouchEnabled
end

-- Điện thoại / máy tính bảng: có cảm ứng, không bàn phím. Chỉ hỏi một lần lúc vào game rồi nhớ, vì trình giả lập
-- của Studio đổi sang "có bàn phím + chuột" ngay khi nhận phím hay chuột thật
local phone: boolean? = nil
function Util.isPhone(): boolean
	if phone == nil then
		phone = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	end
	return phone == true
end

-- Nút sổ (Notebook) và nút sơ đồ (Minimap) trên điện thoại: không có ô phím nên thu lại vừa icon, bo tròn đủ 4 góc,
-- cách mép phải một chút cho thẳng hàng nút Run (px khung thiết kế, nhân cùng tỉ lệ của nút)
Util.PhoneSideButton = { Size = Vector2.new(52, 52), Right = 10 }

-- Nút trong suốt phủ lên một vùng, chạm thì gọi onTap
function Util.tapArea(name: string, parent: Instance, position: UDim2, size: UDim2, onTap: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.Text = ""
	b.AutoButtonColor = false
	b.BackgroundTransparency = 1
	b.Position = position
	b.Size = size
	b.ZIndex = 10
	b.Parent = parent
	b.Activated:Connect(onTap)
	return b
end

-- Nút Exit của mini game trên màn cảm ứng: đè lên dòng "[Q] Exit" góc trên phải panel, chạm = phím Q.
-- Vùng chạm rộng hơn hình nút. Máy không có cảm ứng thì không tạo gì.
local EXIT = {
	Size = Vector2.new(84, 32),
	Margin = Vector2.new(8, 4), -- cách mép phải và mép trên panel
	Pad = Vector2.new(16, 14), -- vùng chạm nới thêm mỗi phía
	TextSize = 18,
	Color = Color3.fromRGB(150, 40, 32),
}
function Util.touchExit(ctx: Context, panel: Instance, panelWidth: number)
	if not Util.isTouch() then
		return
	end
	local area = Util.tapArea(
		"TouchExit",
		panel,
		UDim2.fromOffset(panelWidth - EXIT.Margin.X - EXIT.Size.X - EXIT.Pad.X, EXIT.Margin.Y - EXIT.Pad.Y),
		UDim2.fromOffset(EXIT.Size.X + EXIT.Pad.X * 2, EXIT.Size.Y + EXIT.Pad.Y * 2),
		function()
			ctx.controllers.Input.Tap("MinigameExit")
		end
	)
	area.ZIndex = 50 -- trên mọi thứ trong panel
	local face = Instance.new("TextLabel")
	face.Name = "Face"
	face.Position = UDim2.fromOffset(EXIT.Pad.X, EXIT.Pad.Y)
	face.Size = UDim2.fromOffset(EXIT.Size.X, EXIT.Size.Y)
	face.BackgroundColor3 = EXIT.Color
	face.BorderSizePixel = 0
	face.Font = Enum.Font.GothamBold
	face.TextSize = EXIT.TextSize
	face.TextColor3 = Color3.new(1, 1, 1)
	face.Text = "EXIT"
	face.ZIndex = 51
	face.Parent = area
	Util.corner(face, 8)
end

export type Segment = { bar: Frame, glow: UIStroke }

return Util
