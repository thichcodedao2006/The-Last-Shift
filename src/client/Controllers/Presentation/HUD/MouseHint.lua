--!strict
-- Controllers/Presentation/HUD/MouseHint (cụm K7 Trình bày, phía client)
-- Dòng nhắc góc dưới phải: "Press [Ctrl] to unlock the mouse" (Input "CursorToggle", Player/Cursor).
--   Chuột đang thả thì đổi thành "... to lock ...". Chỉ hiện khi có bàn phím và chuột (máy chỉ cảm ứng thì ẩn).
local UserInputService = game:GetService("UserInputService")

local Util = require(script.Parent.Util)

local MouseHint = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080)
local LOOK = {
	AnchorPoint = Vector2.new(1, 1), -- ghim góc dưới phải của dòng nhắc
	ScreenPoint = Vector2.new(1, 1), -- vào góc dưới phải màn hình
	Offset = Vector2.new(-24, -20), -- cách mép phải, mép dưới
	Height = 34,
	TextSize = 16,
	Font = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold),
	TextColor = Color3.fromRGB(241, 241, 238),
	KeyColor = Color3.fromRGB(255, 170, 40), -- màu chữ [Ctrl]
	Background = Color3.fromRGB(18, 16, 14),
	BackgroundTransparency = 0.35,
	TextTransparency = 0.1,
	UnlockText = "Press %s to unlock the mouse",
	LockText = "Press %s to lock the mouse",
	Key = "[Ctrl]",
}

local holder: Frame
local label: TextLabel
local cursor: any = nil
local shownFree: boolean? = nil

local function text(free: boolean): string
	local key = `<font color="#{LOOK.KeyColor:ToHex()}">{LOOK.Key}</font>`
	return string.format(if free then LOOK.LockText else LOOK.UnlockText, key)
end

function MouseHint.Build(ctx: Util.Context)
	local look = LOOK
	holder = Util.plainFrame("MouseHint", Vector2.new(10, look.Height), Vector2.zero, ctx.gui)
	holder.AnchorPoint = look.AnchorPoint
	holder.AutomaticSize = Enum.AutomaticSize.X
	holder.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	local scale = Instance.new("UIScale")
	scale.Parent = holder
	ctx.addScaled({ frame = holder, scale = scale, screenPoint = look.ScreenPoint, offset = look.Offset, minScale = Util.MinScale })

	label = Instance.new("TextLabel")
	label.Name = "Text"
	label.AnchorPoint = Vector2.new(1, 0)
	label.Position = UDim2.fromScale(1, 0)
	label.AutomaticSize = Enum.AutomaticSize.X
	label.Size = UDim2.fromOffset(0, look.Height)
	label.BackgroundColor3 = look.Background
	label.BackgroundTransparency = look.BackgroundTransparency
	label.FontFace = look.Font
	label.TextSize = look.TextSize
	label.TextColor3 = look.TextColor
	label.TextTransparency = look.TextTransparency
	label.RichText = true
	label.Text = text(false)
	label.Parent = holder
	Util.corner(label, 8)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.Parent = label

	cursor = ctx.controllers.Cursor
end

function MouseHint.Render(_dt: number, _now: number)
	-- Chỉ máy có bàn phím + chuột mới cần (điện thoại không có Ctrl)
	holder.Visible = not Util.isPhone() and UserInputService.KeyboardEnabled and UserInputService.MouseEnabled
	if not holder.Visible then
		return
	end
	local free = cursor ~= nil and cursor.IsFree ~= nil and cursor.IsFree() == true
	if free ~= shownFree then
		shownFree = free
		label.Text = text(free)
	end
end

return MouseHint
