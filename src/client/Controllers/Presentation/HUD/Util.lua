--!strict
-- Controllers/Presentation/HUD/Util (cụm K7 Trình bày, phía client)
-- Hàm và thông số dùng chung cho các phần của HUD.
local TweenService = game:GetService("TweenService")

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

export type Segment = { bar: Frame, glow: UIStroke }

return Util
