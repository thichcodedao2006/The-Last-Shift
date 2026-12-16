--!strict
-- Services/Night/EventDirector (cụm K4 Luật của đêm)
-- Sự kiện cúp điện (Config.PowerOut). Mỗi đêm có trong ByNight cúp đúng một lần:
--   1. Vào ca: bốc ngẫu nhiên một phút game trong Windows, thêm làm mốc của NightClock (đồng hồ dừng đúng mốc,
--      không chạy ×4 qua mốc).
--   2. Tới mốc: loa báo (NightState.PowerWarnAt = giờ server lúc cúp), WarnSeconds giây sau thì cúp các khu
--      Zones của đêm (LightingService.SetPower). Khu không đi được trong đêm thì không bị ảnh hưởng.
--   3. Sửa ở trạm Station (Model tag EventStation, Event = PowerFix, Building = Station):
--        - Cầu dao (Role Breaker): giữ E BreakerHoldSeconds giây để kéo xuống; tự bật lại sau BreakerLatchSeconds.
--          Chơi một mình thì cầu dao ở yên tới khi sửa xong.
--        - Hộp cầu chì (Role Fuse): giữ E tổng FuseSeconds giây, chỉ khi cầu dao đang kéo xuống.
--          Thả tay hay cầu dao bật lại thì dừng nhưng giữ tiến độ (Attribute TienDo 0–1 trên hộp).
--      Thay xong cầu chì thì có điện lại.
--   4. Quá FixDeadlineSeconds giây chưa xong: các khu đó tối tới sáng (NightState.PowerDead), trạm tắt.
-- NightState: PowerWarnAt, PowerFixBy, PowerStation, PowerFixedAt, PowerDead, PowerDeadAt (HUD và âm đọc).
-- Trạm: Attribute CauDaoXuong (cầu dao đang kéo xuống), TienDo (hộp cầu chì).
-- Lệnh debug: /debug outage [now | fix | dead | info]
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local EventDirector = {}

local STATION_TAG = "PowerStation" -- EventDirector gắn cho mọi EventStation có Event = PowerFix
local POWER = Config.PowerOut

local services: { [string]: any } = {}
local nightState: Instance? = nil

type Outage = {
	night: number,
	mark: number, -- phút game sẽ cúp
	zones: { number },
	station: string,
	state: "Waiting" | "Warning" | "Out" | "Fixed" | "Dead",
	breakerUntil: number, -- os.clock(); math.huge khi chơi một mình
	fuseProgress: number, -- 0–1
}

local outage: Outage? = nil
local fuseHold: { [Player]: { started: number, total: number } } = {}

local function setNight(name: string, value: any)
	if nightState then
		nightState:SetAttribute(name, value)
	end
end

local function stations(role: string?): { Instance }
	local list = {}
	local current = outage
	for _, station in CollectionService:GetTagged(STATION_TAG) do
		if station:IsDescendantOf(workspace) and current and station:GetAttribute("Building") == current.station
			and (role == nil or station:GetAttribute("Role") == role) then
			table.insert(list, station)
		end
	end
	return list
end

local function setStationsEnabled()
	local current = outage
	local active = current ~= nil and current.state == "Out"
	for _, station in CollectionService:GetTagged(STATION_TAG) do
		local mine = current ~= nil and station:GetAttribute("Building") == current.station
		services.InteractionService.SetEnabled(station, active and mine)
	end
end

local function breakerDown(): boolean
	local current = outage
	return current ~= nil and current.state == "Out" and os.clock() < current.breakerUntil
end

local function writeStations()
	local current = outage
	local down = breakerDown()
	for _, station in CollectionService:GetTagged(STATION_TAG) do
		local mine = current ~= nil and station:GetAttribute("Building") == current.station
		local role = station:GetAttribute("Role")
		if role == "Breaker" then
			station:SetAttribute("CauDaoXuong", mine and down)
		elseif role == "Fuse" then
			station:SetAttribute("TienDo", if mine and current then current.fuseProgress else 0)
		end
	end
end

local function clearNightState()
	setNight("PowerWarnAt", nil)
	setNight("PowerFixBy", nil)
	setNight("PowerStation", nil)
	setNight("PowerFixedAt", nil)
	setNight("PowerDead", false)
	setNight("PowerDeadAt", nil)
end

local function setZones(zones: { number }, on: boolean)
	for _, zone in zones do
		services.LightingService.SetPower(zone, on)
	end
end

-- Các bước của sự kiện

local function finish(state: "Fixed" | "Dead")
	local current = outage
	if current == nil or current.state ~= "Out" then
		return
	end
	current.state = state
	current.breakerUntil = 0
	fuseHold = {}
	setNight("PowerFixBy", nil)
	if state == "Fixed" then
		setZones(current.zones, true)
		setNight("PowerFixedAt", workspace:GetServerTimeNow())
		print(`[EventDirector] Đã sửa xong trạm {current.station}: có điện lại`)
	else
		setNight("PowerDead", true)
		setNight("PowerDeadAt", workspace:GetServerTimeNow())
		print(`[EventDirector] Quá hạn sửa trạm {current.station}: khu {table.concat(current.zones, ", ")} tối tới sáng`)
	end
	setStationsEnabled()
	writeStations()
end

local function cut()
	local current = outage
	if current == nil or current.state ~= "Warning" then
		return
	end
	current.state = "Out"
	current.breakerUntil = 0
	current.fuseProgress = 0
	setZones(current.zones, false)
	setNight("PowerWarnAt", nil)
	setNight("PowerStation", current.station)
	setNight("PowerFixBy", workspace:GetServerTimeNow() + POWER.FixDeadlineSeconds)
	setStationsEnabled()
	writeStations()
	print(`[EventDirector] Cúp điện khu {table.concat(current.zones, ", ")}; sửa ở trạm {current.station}`)
	local token = current
	task.delay(POWER.FixDeadlineSeconds, function()
		if outage == token then
			finish("Dead")
		end
	end)
end

local function announce()
	local current = outage
	if current == nil or current.state ~= "Waiting" then
		return
	end
	current.state = "Warning"
	setNight("PowerWarnAt", workspace:GetServerTimeNow() + POWER.WarnSeconds)
	local token = current
	task.delay(POWER.WarnSeconds, function()
		if outage == token then
			cut()
		end
	end)
end

-- Vào ca: bốc giờ cúp và thêm mốc cho đồng hồ
local function schedule()
	local previous = outage
	if previous then
		setZones(previous.zones, true)
	end
	outage = nil
	fuseHold = {}
	clearNightState()
	local night = services.NightDirector.Night()
	local plan = POWER.ByNight[night]
	if plan == nil then
		setStationsEnabled()
		writeStations()
		return
	end
	local window = POWER.Windows[math.random(1, #POWER.Windows)]
	local mark = math.random(window[1], window[2])
	outage = {
		night = night,
		mark = mark,
		zones = plan.Zones,
		station = plan.Station,
		state = "Waiting",
		breakerUntil = 0,
		fuseProgress = 0,
	}
	services.NightClock.AddMark(mark)
	setStationsEnabled()
	writeStations()
	print(`[EventDirector] Đêm {night}: cúp điện lúc {mark // 60}h{string.format("%02d", mark % 60)}, trạm {plan.Station}`)
end

-- Tương tác ở trạm

local function solo(): boolean
	return #services.NightDirector.Players() <= 1
end

local function registerStations()
	services.InteractionService.Register(STATION_TAG, {
		HoldSeconds = function(p: Player, target: Instance): number
			if target:GetAttribute("Role") == "Fuse" then
				local current = outage
				local left = POWER.FuseSeconds * (1 - (if current then current.fuseProgress else 0))
				local total = left * services.RoleService.Stat(p, "TaskHoldTime")
				-- Tiến độ đã làm tính theo tỉ lệ thời gian giữ: lưu lúc bắt đầu để OnCancel cộng phần đã làm
				fuseHold[p] = { started = os.clock(), total = POWER.FuseSeconds * services.RoleService.Stat(p, "TaskHoldTime") }
				return math.max(0.5, left)
			end
			return POWER.BreakerHoldSeconds
		end,
		Text = function(target: Instance): string
			return if target:GetAttribute("Role") == "Fuse" then "Replace the fuse" else "Pull the breaker"
		end,
		CanUse = function(_p: Player, target: Instance): boolean
			local current = outage
			if current == nil or current.state ~= "Out" or target:GetAttribute("Building") ~= current.station then
				return false
			end
			if target:GetAttribute("Role") == "Fuse" then
				return breakerDown()
			end
			return not breakerDown()
		end,
		ShouldStop = function(_p: Player, target: Instance, _minigame: string?): string?
			if target:GetAttribute("Role") == "Fuse" and not breakerDown() then
				return "breaker"
			end
			return nil
		end,
		OnCancel = function(p: Player, target: Instance, _reason: string)
			local hold = fuseHold[p]
			fuseHold[p] = nil
			local current = outage
			if hold and current and current.state == "Out" and target:GetAttribute("Role") == "Fuse" then
				local done = (os.clock() - hold.started) / hold.total
				current.fuseProgress = math.clamp(current.fuseProgress + done, 0, 0.99)
				writeStations()
			end
		end,
		OnComplete = function(p: Player, target: Instance)
			fuseHold[p] = nil
			local current = outage
			if current == nil or current.state ~= "Out" then
				return
			end
			if target:GetAttribute("Role") == "Fuse" then
				current.fuseProgress = 1
				finish("Fixed")
				return
			end
			current.breakerUntil = if solo() then math.huge else os.clock() + POWER.BreakerLatchSeconds
			writeStations()
			if current.breakerUntil ~= math.huge then
				local token = current
				task.delay(POWER.BreakerLatchSeconds + 0.05, function()
					if outage == token then
						writeStations() -- cầu dao tự bật lại
					end
				end)
			end
		end,
	})
end

-- Lệnh debug

local function outageCommand(_p: Player, action: string?)
	local current = outage
	if current == nil then
		print("[Debug] Đêm này không có sự kiện cúp điện (Config.PowerOut.ByNight)")
		return
	end
	if action == "now" then
		if current.state == "Waiting" then
			announce()
		end
	elseif action == "fix" then
		finish("Fixed")
	elseif action == "dead" then
		finish("Dead")
	end
	print(`[Debug] Cúp điện: {current.state} · mốc {current.mark} phút · trạm {current.station} · khu {table.concat(current.zones, ", ")} · cầu dao xuống {breakerDown()} · cầu chì {math.floor(current.fuseProgress * 100)}%`)
end

function EventDirector.Init(s: { [string]: any })
	services = s
end

function EventDirector.Start()
	for _, station in CollectionService:GetTagged("EventStation") do
		if station:GetAttribute("Event") == "PowerFix" and station:IsDescendantOf(workspace) then
			services.InteractionService.SetEnabled(station, false) -- tắt trước khi đăng ký để không lộ "E"
			CollectionService:AddTag(station, STATION_TAG)
		end
	end
	registerStations()
	services.DebugService.Register("outage", outageCommand)

	services.NightClock.MarkReached:Connect(function(minute: number)
		local current = outage
		if current and current.state == "Waiting" and minute == current.mark then
			announce()
		end
	end)

	nightState = ReplicatedStorage:WaitForChild("NightState", 10)
	clearNightState()
	setStationsEnabled()
	writeStations()
	if nightState then
		nightState:GetAttributeChangedSignal("Phase"):Connect(function()
			if nightState and nightState:GetAttribute("Phase") == "Night" then
				task.defer(schedule) -- NightDirector gọi NightClock.Reset ngay sau khi đặt Phase: thêm mốc sau đó
			end
		end)
		if nightState:GetAttribute("Phase") == "Night" then
			task.defer(schedule)
		end
	end
end

return EventDirector
