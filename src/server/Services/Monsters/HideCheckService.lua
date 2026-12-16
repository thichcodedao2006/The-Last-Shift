--!strict
-- Services/Monsters/HideCheckService (cụm K5, server) · canh vạch khi núp tủ (Thành 15/12)
--   - Khuất hẳn trong tủ (HidingService.Changed, cửa đã đóng) Config.Hiding.Check.FirstSeconds giây thì hiện lần 1.
--   - Mỗi lần: client có RoundSeconds giây để bấm khi vạch nằm trong vùng xanh. Trúng 1 lần là qua; trượt hoặc
--     hết giờ là bị đẩy ra khỏi tủ (HidingService.Eject).
--   - Qua thì IntervalSeconds giây sau hiện lần kế, khó hơn (GreenPct / Speed theo lần, lần 4 trở đi như lần 3).
--   - Ra khỏi tủ (tự ra, bị đẩy, nằm bò, chết) thì dừng; lần vào sau làm lại từ lần 1.
--   - Bị đẩy ra vì trượt / hết giờ thì tủ đó khoá LockSeconds giây (không ai vào được); bấm vào thì client hiện
--     "Tủ bị khóa" (Fx "HideLocked").
-- Giao lượt qua Attribute của người chơi: HideCheckId (mã lượt), HideCheckLevel (1, 2, 3), HideCheckEnd (giờ server
-- hết hạn). Client (Controllers/Monsters/HideCheck) gửi kết quả qua Remote HideCheck (mã lượt, "Done" | "Fail").
-- Lệnh debug: /debug hidecheck (in trạng thái) · /debug hidecheck now (hiện lần kế ngay)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

type Session = {
	spot: Model,        -- tủ đang núp
	round: number,      -- số lần đã hiện
	id: number?,        -- mã lượt đang chờ kết quả (nil: đang nghỉ giữa hai lần)
	startedAt: number,  -- giờ server lúc hiện lượt đang chờ
}

local HideCheckService = {}

local services: { [string]: any } = {}
local sessions: { [Player]: Session } = {}
local nextId = 0

local MIN_ANSWER_SECONDS = 0.1 -- kết quả tới sớm hơn bấy nhiêu giây sau khi hiện thì bỏ (gửi bừa)

local function rules()
	return Config.Hiding.Check
end

local function clearAttributes(p: Player)
	p:SetAttribute("HideCheckId", nil)
	p:SetAttribute("HideCheckLevel", nil)
	p:SetAttribute("HideCheckEnd", nil)
end

local function stop(p: Player)
	sessions[p] = nil
	clearAttributes(p)
end

local function fail(p: Player, s: Session, reason: string)
	if sessions[p] ~= s then
		return
	end
	print(`[HideCheck] {p.Name} trượt lần {s.round} ({reason}): bị đẩy ra khỏi tủ, tủ khoá {rules().LockSeconds} giây`)
	stop(p)
	services.HidingService.LockSpot(s.spot, rules().LockSeconds)
	services.HidingService.Eject(p)
end

local function startRound(p: Player, s: Session)
	local c = rules()
	if sessions[p] ~= s or s.id ~= nil then
		return
	end
	if not services.HidingService.IsHidden(p) then
		stop(p)
		return
	end
	s.round += 1
	nextId += 1
	local id = nextId
	s.id = id
	local now = workspace:GetServerTimeNow()
	s.startedAt = now
	p:SetAttribute("HideCheckLevel", math.min(s.round, #c.GreenPct))
	p:SetAttribute("HideCheckEnd", now + c.RoundSeconds)
	p:SetAttribute("HideCheckId", id) -- ghi sau cùng: client mở khi thấy mã mới
	task.delay(c.RoundSeconds + c.GraceSeconds, function()
		if sessions[p] == s and s.id == id then
			fail(p, s, "hết giờ")
		end
	end)
end

-- Hẹn lượt kế sau `delay` giây (chỉ chạy nếu phiên vẫn còn và không có lượt nào đang chờ)
local function schedule(p: Player, s: Session, delay: number)
	task.delay(delay, function()
		startRound(p, s)
	end)
end

local function pass(p: Player, s: Session)
	s.id = nil
	clearAttributes(p)
	schedule(p, s, rules().IntervalSeconds)
end

local function onHidden(p: Player, hidden: boolean, spot: Model?)
	local c = rules()
	if not hidden then
		stop(p)
		return
	end
	local kind = spot and spot:GetAttribute("Kind")
	if spot == nil or not c.Enabled or typeof(kind) ~= "string" or not c.Kinds[kind] then
		return
	end
	stop(p)
	local s: Session = { spot = spot, round = 0, id = nil, startedAt = 0 }
	sessions[p] = s
	schedule(p, s, c.FirstSeconds)
end

local function onResult(p: Player, id: number, result: string)
	local s = sessions[p]
	if s == nil or s.id ~= id then
		return -- lượt cũ hoặc đã hết giờ
	end
	if result == "Done" then
		if workspace:GetServerTimeNow() - s.startedAt < MIN_ANSWER_SECONDS then
			return
		end
		pass(p, s)
	elseif result == "Fail" then
		fail(p, s, "bấm trượt")
	end
end

local function debugCommand(p: Player, arg: string?)
	local s = sessions[p]
	if arg == "now" and s and s.id == nil then
		startRound(p, s)
		s = sessions[p]
	end
	if s then
		print(`[Debug] Canh vạch: đã hiện {s.round} lần · {if s.id then "đang chờ lượt " .. s.id else "đang nghỉ"}`)
	else
		print(`[Debug] Canh vạch: không chạy (chưa khuất trong tủ hoặc Config.Hiding.Check.Enabled = false)`)
	end
end

function HideCheckService.Init(s: { [string]: any })
	services = s
end

function HideCheckService.Start()
	services.HidingService.Changed:Connect(onHidden)
	services.HidingService.Blocked:Connect(function(p: Player, _spot: Model, left: number)
		Net.FireClient("Fx", p, "HideLocked", left)
	end)
	Net.OnServer("HideCheck", onResult)
	Players.PlayerRemoving:Connect(function(p: Player)
		sessions[p] = nil
	end)
	if services.DebugService then
		services.DebugService.Register("hidecheck", debugCommand)
	end
end

return HideCheckService
