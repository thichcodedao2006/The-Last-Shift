--!strict
-- Controllers/Presentation/HUD/StartNotice (cụm K7 Trình bày, phía client)
-- Dòng thông báo giữa màn hình, ngay dưới đồng hồ, lúc chưa vào ca:
--   Phase = "Waiting": "Đang đợi người chơi khác... (1/4)" + "Bắt đầu sau 27 giây" (hết chờ thì bắt đầu với số người đang có)
--                      đủ người: "Đủ người, bắt đầu sau 5 giây"
--   StartAt (NightDirector chờ StartDelaySeconds trước khi đồng hồ chạy): "Bắt đầu sau 3"
--   Còn lại thì ẩn.
-- Đọc ReplicatedStorage.NightState: Phase, WaitPlayers, WaitExpected, WaitEndsAt, StartAt (giờ server, do NightDirector ghi).
-- Chữ cỡ một nửa đồng hồ, cùng font Special Elite, trắng viền đen.
local Util = require(script.Parent.Util)

local StartNotice = {}

-- Thông số hình ảnh (px trên khung thiết kế 1920×1080), không phải số cân bằng game
local LOOK = {
	AnchorPoint = Vector2.new(0.5, 0),
	ScreenPoint = Vector2.new(0.5, 0),
	Offset = Vector2.new(0, 72), -- ngay dưới đồng hồ (đồng hồ cao 60, cách mép trên 10)
	Size = Vector2.new(720, 64),
	Font = Font.new("rbxasset://fonts/families/SpecialElite.json"), -- giống đồng hồ
	TextSize = 25, -- một nửa đồng hồ (50)
	Color = Color3.new(1, 1, 1),
	Stroke = Color3.new(0, 0, 0),
	StrokeTransparency = 0,
	LineHeight = 1.15,
}

local label: TextLabel
local nightState: Instance? = nil

local function build(ctx: Util.Context)
	local look = LOOK
	local frame = Util.plainFrame("StartNotice", look.Size, Vector2.zero, ctx.gui)
	frame.AnchorPoint = look.AnchorPoint
	frame.Position = UDim2.new(look.ScreenPoint.X, look.Offset.X, look.ScreenPoint.Y, look.Offset.Y)
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	ctx.addScaled({ frame = frame, scale = scale, screenPoint = look.ScreenPoint, offset = look.Offset, minScale = Util.MinScale })

	label = Instance.new("TextLabel")
	label.Name = "Text"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.FontFace = look.Font
	label.TextSize = look.TextSize
	label.TextColor3 = look.Color
	label.TextStrokeColor3 = look.Stroke
	label.TextStrokeTransparency = look.StrokeTransparency
	label.LineHeight = look.LineHeight
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Text = ""
	label.Visible = false
	label.Parent = frame
end

local function secondsUntil(at: any): number?
	if type(at) ~= "number" then
		return nil
	end
	return math.max(0, math.ceil(at - workspace:GetServerTimeNow()))
end

local function textNow(state: Instance): string?
	local phase = state:GetAttribute("Phase")
	if phase == "Waiting" then
		local count = state:GetAttribute("WaitPlayers")
		local expected = state:GetAttribute("WaitExpected")
		local left = secondsUntil(state:GetAttribute("WaitEndsAt"))
		if type(count) == "number" and type(expected) == "number" and count >= expected then
			return if left then `Đủ người, bắt đầu sau {left} giây` else "Đủ người, chuẩn bị bắt đầu..."
		end
		local text = "Đang đợi người chơi khác..."
		if type(count) == "number" and type(expected) == "number" then
			text ..= ` ({count}/{expected})`
		end
		if left then
			text ..= `\nBắt đầu sau {left} giây`
		end
		return text
	end
	local left = secondsUntil(state:GetAttribute("StartAt"))
	if left then
		return `Bắt đầu sau {left}`
	end
	return nil
end

function StartNotice.Build(ctx: Util.Context)
	build(ctx)
end

function StartNotice.Start(ctx: Util.Context)
	nightState = ctx.nightState
end

function StartNotice.Render(_dt: number, _now: number)
	local state = nightState
	if state == nil then
		return
	end
	local text = textNow(state)
	label.Visible = text ~= nil
	if text and label.Text ~= text then
		label.Text = text
	end
end

return StartNotice
