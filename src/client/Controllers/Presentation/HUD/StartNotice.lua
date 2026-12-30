--!strict
-- Controllers/Presentation/HUD/StartNotice (cụm K7 Trình bày, phía client)
-- Dòng thông báo giữa màn hình, ngay dưới đồng hồ, lúc chưa vào ca:
--   Phase = "Waiting": "Đang đợi người chơi khác... (1/4)" + "Bắt đầu sau 27 giây" (hết chờ thì bắt đầu với số người đang có)
--                      đủ người: "Đủ người, bắt đầu sau 5 giây"
--   StartAt (NightDirector chờ StartDelaySeconds trước khi đồng hồ chạy): "Bắt đầu sau 3"
--   Sự kiện cúp điện (EventDirector): PowerWarnAt → "Loa: sắp cúp điện! (5)"; PowerFixBy → "Mất điện! Sửa ở trạm điện 06 · còn 3:42";
--                      PowerFixedAt / PowerDeadAt → báo vài giây "Đã có điện lại" / "Too late: no power until dawn".
--   RunHome (Thành 17/12, Đêm 1 lúc 5h, NightDirector): "Guards are coming! Run to a safe house!"; mình đã vào
--                      khu an toàn (Attribute InSafeZone) thì "You're safe. Waiting for others (1/2)".
--   Assemble (Tiến 19/12, đêm có boss từ 5h30): "Gather inside the Lakeside Canteen (1/2)".
--   Điểm danh (20/12, EventDirector): RollCallBy → "Assemble at the yard next to the canteen!" + "Stand on a marked spot (1/3) · 0:42 left";
--                      mình đã có ô (Player.RollCallSpot) thì "You're on spot 2. Waiting for others (2/3) · 0:42";
--                      sau đó vài giây "You missed the assembly!" (Player.RollCallMissedAt) hoặc "Assembly complete".
--   Còn lại thì ẩn.
-- Đọc ReplicatedStorage.NightState: Phase, WaitPlayers, WaitExpected, WaitEndsAt, StartAt (giờ server, do NightDirector ghi).
-- Chữ cỡ một nửa đồng hồ, cùng font Special Elite, trắng viền đen.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local BuildingNames = require(script.Parent.BuildingNames)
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

-- Sự kiện cúp điện
local POWER_NOTICE_SECONDS = 5 -- "Đã có điện lại" / "mất điện tới sáng" hiện bấy nhiêu giây

local function powerText(state: Instance): string?
	local warnLeft = secondsUntil(state:GetAttribute("PowerWarnAt"))
	if warnLeft then
		return `Loudspeaker: power cut incoming! ({warnLeft})`
	end
	local fixLeft = secondsUntil(state:GetAttribute("PowerFixBy"))
	if fixLeft and state:GetAttribute("PowerOut") == true then
		local station = state:GetAttribute("PowerStation")
		return `Power out! Fix it at power station {station or "?"} ·  {fixLeft // 60}:{string.format("%02d", fixLeft % 60)} left`
	end
	local now = workspace:GetServerTimeNow()
	local deadAt = state:GetAttribute("PowerDeadAt")
	if type(deadAt) == "number" and now - deadAt < POWER_NOTICE_SECONDS then
		return "Too late: no power until dawn"
	end
	local fixedAt = state:GetAttribute("PowerFixedAt")
	if type(fixedAt) == "number" and now - fixedAt < POWER_NOTICE_SECONDS then
		return "Power is back"
	end
	return nil
end

-- Điểm danh (Đêm 2)
local ROLL_PLACE = "the yard next to the canteen" -- chỗ đặt ô điểm danh (sân phía đông căng tin 33)

local function clockText(seconds: number): string
	return `{seconds // 60}:{string.format("%02d", seconds % 60)}`
end

local function rollCallText(state: Instance, me: Player): string?
	local now = workspace:GetServerTimeNow()
	local noticeSeconds = Config.RollCall.DoneNoticeSeconds
	local left = secondsUntil(state:GetAttribute("RollCallBy"))
	if left then
		if me:GetAttribute("State") == "Downed" then
			return nil -- đang gục thì không phải điểm danh; chỗ này dành cho đồng hồ gục
		end
		local count = state:GetAttribute("RollCallCount") or 0
		local total = state:GetAttribute("RollCallTotal") or 0
		local spot = me:GetAttribute("RollCallSpot")
		if type(spot) == "number" then
			return `You're on spot {spot}. Waiting for others ({count}/{total}) · {clockText(left)}`
		end
		return `Assemble at {ROLL_PLACE}!\nStand on a marked spot ({count}/{total}) · {clockText(left)} left`
	end
	local missedAt = me:GetAttribute("RollCallMissedAt")
	if type(missedAt) == "number" and now - missedAt < noticeSeconds then
		return "You missed the assembly!"
	end
	local doneAt = state:GetAttribute("RollCallDoneAt")
	if type(doneAt) == "number" and now - doneAt < noticeSeconds then
		return "Assembly complete"
	end
	return nil
end

local function textNow(state: Instance): string?
	local phase = state:GetAttribute("Phase")
	if phase == "Waiting" then
		local count = state:GetAttribute("WaitPlayers")
		local expected = state:GetAttribute("WaitExpected")
		local left = secondsUntil(state:GetAttribute("WaitEndsAt"))
		if type(count) == "number" and type(expected) == "number" and count >= expected then
			return if left then `Everyone's here. Starting in {left}s` else "Everyone's here. Get ready..."
		end
		local text = "Waiting for other players..."
		if type(count) == "number" and type(expected) == "number" then
			text ..= ` ({count}/{expected})`
		end
		if left then
			text ..= `\nStarting in {left}s`
		end
		return text
	end
	local left = secondsUntil(state:GetAttribute("StartAt"))
	if left then
		return `Starting in {left}`
	end
	local me = Players.LocalPlayer
	-- đang gục: chỗ này dành cho đồng hồ gục và hướng dẫn hồi sinh (Downed), không chồng chữ
	if state:GetAttribute("RunHome") == true and phase == "Night" and me:GetAttribute("State") ~= "Downed" then
		if me:GetAttribute("InSafeZone") == true then
			local home, total = 0, 0
			for _, p in Players:GetPlayers() do
				if p:GetAttribute("State") ~= "Dead" then
					total += 1
					if p:GetAttribute("InSafeZone") == true then
						home += 1
					end
				end
			end
			return `You're safe. Waiting for others ({home}/{total})`
		end
		return "Guards are coming! Run to a safe house!"
	end
	-- Đêm có boss (NightDirector, Tiến 19/12): tập hợp ở khu an toàn rồi vào đánh boss
	local assemble = state:GetAttribute("Assemble")
	if assemble ~= nil and phase == "Night" then
		local count = state:GetAttribute("AssembleCount") or 0
		local total = state:GetAttribute("AssembleTotal") or 0
		return `Gather inside the {BuildingNames.Get(tostring(assemble))}! ({count}/{total})\nShift almost over. At 6:00 everyone goes in anyway`
	end
	if phase == "Night" then
		local roll = rollCallText(state, me)
		if roll then
			return roll
		end
	end
	return powerText(state)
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
