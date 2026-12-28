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
--
-- Điểm danh (Config.RollCall, chốt 20/12). Đêm có trong MinuteByNight điểm danh đúng một lần:
--   1. Vào ca: thêm mốc cho NightClock. Tới mốc thì dừng đồng hồ (Hold "rollcall"); đang cúp điện thì chờ sửa xong
--      (hay quá hạn) rồi mới bắt đầu. Đã xong hết task trước mốc thì bỏ qua.
--   2. Bắt đầu: loa báo (NightState.RollCallBy = giờ server hết hạn), quái bị cất (MonsterAI.SetMode "Suppressed").
--      Mỗi người còn sống, không gục, đứng vào một ô (tag EventStation, Event = RollCall, Role = Slot).
--      Mỗi ô một người; đủ người thì xong sớm.
--   3. Hết giờ: ai chưa có ô bị jumpscare (Fx "Scare" "Door") và mất SanityLoss. Quái trở lại, đồng hồ chạy tiếp.
--   Xong hết task giữa lúc điểm danh, hay hết pha Night, thì huỷ, không phạt.
-- NightState: RollCallBy, RollCallCount, RollCallTotal, RollCallDoneAt. Player: RollCallSpot (số ô đang đứng),
-- RollCallMissedAt (giờ server lúc bị phạt). Ô: Occupant (tên người đang đứng, "" nếu trống).
-- Lệnh debug: /debug rollcall [now | end | info]
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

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

local ROLL = Config.RollCall
local ROLL_HOLD = "rollcall" -- lý do dừng đồng hồ (NightClock.Hold)
local ROLL_TICK = 0.25 -- giây giữa hai lần kiểm ai đang đứng ở ô

type RollCall = {
	night: number,
	mark: number, -- phút game điểm danh
	state: "Waiting" | "Pending" | "Active" | "Done",
	endsAt: number, -- giờ server hết hạn (lúc Active)
}

local rollCall: RollCall? = nil
local startPendingRollCall: () -> () -- gán ở phần Điểm danh; finish() gọi khi hết cúp điện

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

local function breakerDown(): boolean
	local current = outage
	return current ~= nil and current.state == "Out" and os.clock() < current.breakerUntil
end

-- Ghi trạng thái trạm và bật "E" theo đúng CanUse: cầu dao chỉ khi đang bật, hộp cầu chì chỉ khi cầu dao đang
-- kéo xuống. Không thì "E" vẫn hiện mà bấm không có gì (chơi một mình kéo cầu dao xong, cầu dao ở yên dưới)
local function writeStations()
	local current = outage
	local down = breakerDown()
	local active = current ~= nil and current.state == "Out"
	for _, station in CollectionService:GetTagged(STATION_TAG) do
		local mine = current ~= nil and station:GetAttribute("Building") == current.station
		local role = station:GetAttribute("Role")
		services.InteractionService.SetEnabled(station, active and mine and (role == "Fuse") == down)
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
	writeStations()
	startPendingRollCall() -- điểm danh tới mốc lúc đang cúp điện thì bắt đầu bây giờ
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
		-- Thay cầu chì là mini game Sửa tủ điện (MG13); xong là sửa xong luôn, thoát thì làm lại (client giữ tiến độ)
		Minigame = function(_p: Player, target: Instance): (string?, number?, number?)
			local settings = Config.Task.Minigame
			local kind = POWER.FuseMinigame
			if target:GetAttribute("Role") ~= "Fuse" or not settings.Enabled or kind == nil then
				return nil, nil, nil
			end
			local seconds = settings.MinSeconds[kind]
			if seconds == nil then
				return nil, nil, nil -- chưa khai báo số giây tối thiểu: giữ E như cũ
			end
			return kind, seconds, settings.MaxSeconds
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

-- Điểm danh ------------------------------------------------------------------

local function rollSlots(): { BasePart }
	local list: { BasePart } = {}
	for _, slot in CollectionService:GetTagged("EventStation") do
		if slot:IsA("BasePart") and slot:IsDescendantOf(workspace) and slot:GetAttribute("Event") == "RollCall" then
			table.insert(list, slot)
		end
	end
	table.sort(list, function(a, b)
		local sa, sb = a:GetAttribute("Slot"), b:GetAttribute("Slot")
		if typeof(sa) == "number" and typeof(sb) == "number" and sa ~= sb then
			return sa < sb
		end
		return a.Name < b.Name
	end)
	return list
end

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Người phải điểm danh: còn trong trận, không chết, không gục
local function rollRequired(): { Player }
	local list: { Player } = {}
	for _, p in services.NightDirector.Players() do
		local state = services.PlayerState.Get(p)
		if state ~= "Dead" and state ~= "Downed" then
			table.insert(list, p)
		end
	end
	table.sort(list, function(a, b)
		return a.UserId < b.UserId
	end)
	return list
end

-- Đứng trong ô: chân người trong khung ô theo X, Z; theo Y cho dư vì ô có thể thấp hơn tâm người
local function standsIn(slot: BasePart, pos: Vector3): boolean
	local localPos = slot.CFrame:PointToObjectSpace(pos)
	local half = slot.Size / 2
	return math.abs(localPos.X) <= half.X and math.abs(localPos.Z) <= half.Z and math.abs(localPos.Y) <= half.Y + 4
end

-- Mỗi ô một người: trả về người → số ô, và số người đã có ô
local function rollAssign(required: { Player }): ({ [Player]: number }, number)
	local spot: { [Player]: number } = {}
	local count = 0
	for index, slot in rollSlots() do
		local occupant: Player? = nil
		for _, p in required do
			local root = rootOf(p)
			if spot[p] == nil and root and standsIn(slot, root.Position) then
				occupant = p
				break
			end
		end
		slot:SetAttribute("Occupant", if occupant then occupant.Name else "")
		if occupant then
			local number = slot:GetAttribute("Slot")
			spot[occupant] = if typeof(number) == "number" then number else index
			count += 1
		end
	end
	return spot, count
end

local function clearRollMarks()
	for _, slot in rollSlots() do
		slot:SetAttribute("Occupant", nil)
	end
	for _, p in services.NightDirector.Players() do
		p:SetAttribute("RollCallSpot", nil)
	end
	setNight("RollCallBy", nil)
	setNight("RollCallCount", nil)
	setNight("RollCallTotal", nil)
end

local function allTasksDone(): boolean
	local done, _minimum, total = services.TaskService.Progress()
	return total > 0 and done >= total
end

-- Quái hiện ra trước mặt rồi lao vào camera (ScareFx "Door"), trừ sanity
local function rollPunish(p: Player)
	p:SetAttribute("RollCallMissedAt", workspace:GetServerTimeNow())
	services.SanityService.Change(p, -ROLL.SanityLoss, "rollcall")
	local root = rootOf(p)
	if root == nil then
		return
	end
	-- mất sanity xong thì gục / chết (đêm có thể đã kết thúc), hoặc đang trong cảnh hù khác: không cho ma lao ra nữa
	if services.PlayerState.Get(p) ~= "Alive" or not services.ScareService.Hold(p, ROLL.ScareHoldSeconds) then
		return
	end
	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	look = if look.Magnitude > 1e-3 then look.Unit else Vector3.new(0, 0, -1)
	local at = root.Position + look * ROLL.ScareDistance
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = {}
	for _, other in services.NightDirector.Players() do
		if other.Character then
			table.insert(ignore, other.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	local hit = workspace:Raycast(at + Vector3.new(0, 3, 0), Vector3.new(0, -20, 0), params)
	local feet = if hit then hit.Position else at - Vector3.new(0, 3, 0)
	local spot = CFrame.lookAt(feet, Vector3.new(root.Position.X, feet.Y, root.Position.Z))
	Net.FireClient("Fx", p, "Scare", "Door", spot)
end

-- Kết thúc điểm danh. punish: phạt người chưa có ô (hết giờ); false khi xong sớm hay bị huỷ
local function endRollCall(punish: boolean, why: string)
	local current = rollCall
	if current == nil or (current.state ~= "Active" and current.state ~= "Pending") then
		return
	end
	local wasActive = current.state == "Active"
	current.state = "Done"
	local missed: { string } = {}
	if wasActive then
		local required = rollRequired()
		local spot = rollAssign(required)
		if punish then
			for _, p in required do
				if spot[p] == nil then
					table.insert(missed, p.Name)
					rollPunish(p)
				end
			end
		end
		setNight("RollCallDoneAt", workspace:GetServerTimeNow())
		local alarm = nightState ~= nil and nightState:GetAttribute("Alarm") == true
		services.MonsterAI.SetMode(if alarm then "Alarm" else "Normal")
	end
	clearRollMarks()
	services.NightClock.Release(ROLL_HOLD)
	local who = if #missed > 0 then table.concat(missed, ", ") else "không ai"
	print(`[EventDirector] Hết điểm danh ({why}); bị phạt: {who}`)
end

local function rollTick(current: RollCall)
	while rollCall == current and current.state == "Active" do
		if allTasksDone() then
			endRollCall(false, "đã xong hết task")
			return
		end
		local required = rollRequired()
		local spot, count = rollAssign(required)
		for _, p in services.NightDirector.Players() do
			p:SetAttribute("RollCallSpot", spot[p])
		end
		setNight("RollCallCount", count)
		setNight("RollCallTotal", #required)
		if #required > 0 and count >= #required then
			endRollCall(false, "đủ người")
			return
		end
		if workspace:GetServerTimeNow() >= current.endsAt then
			endRollCall(true, "hết giờ")
			return
		end
		task.wait(ROLL_TICK)
	end
end

local function startRollCall()
	local current = rollCall
	if current == nil or (current.state ~= "Waiting" and current.state ~= "Pending") then
		return
	end
	if #rollSlots() == 0 then
		warn("[EventDirector] Không có ô điểm danh (tag EventStation, Event = RollCall) trên map: bỏ qua điểm danh")
		current.state = "Done"
		services.NightClock.Release(ROLL_HOLD)
		return
	end
	current.state = "Active"
	current.endsAt = workspace:GetServerTimeNow() + ROLL.Seconds
	services.NightClock.Hold(ROLL_HOLD)
	services.MonsterAI.SetMode("Suppressed")
	setNight("RollCallDoneAt", nil)
	setNight("RollCallBy", current.endsAt)
	print(`[EventDirector] Điểm danh: {ROLL.Seconds} giây, {#rollRequired()} người`)
	task.spawn(rollTick, current)
end

startPendingRollCall = function()
	local current = rollCall
	if current and current.state == "Pending" then
		startRollCall()
	end
end

-- Tới mốc điểm danh
local function onRollMark()
	local current = rollCall
	if current == nil or current.state ~= "Waiting" then
		return
	end
	if allTasksDone() then
		current.state = "Done"
		print("[EventDirector] Tới giờ điểm danh nhưng đã xong hết task: bỏ qua")
		return
	end
	services.NightClock.Hold(ROLL_HOLD)
	local power = outage
	if power and (power.state == "Warning" or power.state == "Out") then
		current.state = "Pending"
		print("[EventDirector] Tới giờ điểm danh lúc đang cúp điện: chờ sửa xong")
		return
	end
	startRollCall()
end

-- Vào ca: thêm mốc điểm danh cho đồng hồ
local function scheduleRollCall()
	if rollCall then
		endRollCall(false, "sang ca mới")
	end
	rollCall = nil
	clearRollMarks()
	setNight("RollCallDoneAt", nil)
	for _, p in services.NightDirector.Players() do
		p:SetAttribute("RollCallMissedAt", nil)
	end
	local night = services.NightDirector.Night()
	local mark = ROLL.MinuteByNight[night]
	if mark == nil then
		return
	end
	rollCall = { night = night, mark = mark, state = "Waiting", endsAt = 0 }
	services.NightClock.AddMark(mark)
	print(`[EventDirector] Đêm {night}: điểm danh lúc {mark // 60}h{string.format("%02d", mark % 60)}`)
end

local function rollCallCommand(_p: Player, action: string?)
	local current = rollCall
	if current == nil then
		print("[Debug] Đêm này không có điểm danh (Config.RollCall.MinuteByNight)")
		return
	end
	if action == "now" then
		if current.state == "Waiting" then
			current.state = "Pending"
			services.NightClock.Hold(ROLL_HOLD)
			startRollCall()
		end
	elseif action == "end" then
		endRollCall(true, "lệnh debug")
	end
	local left = math.max(0, math.ceil(current.endsAt - workspace:GetServerTimeNow()))
	print(`[Debug] Điểm danh: {current.state} · mốc {current.mark} phút · {#rollSlots()} ô · còn {left} giây`)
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
	services.DebugService.Register("rollcall", rollCallCommand)

	services.NightClock.MarkReached:Connect(function(minute: number)
		local current = outage
		if current and current.state == "Waiting" and minute == current.mark then
			announce()
		end
		local roll = rollCall
		if roll and roll.state == "Waiting" and minute == roll.mark then
			onRollMark()
		end
	end)

	nightState = ReplicatedStorage:WaitForChild("NightState", 10)
	clearNightState()
	writeStations()
	if nightState then
		nightState:GetAttributeChangedSignal("Phase"):Connect(function()
			if nightState and nightState:GetAttribute("Phase") == "Night" then
				task.defer(schedule) -- NightDirector gọi NightClock.Reset ngay sau khi đặt Phase: thêm mốc sau đó
				task.defer(scheduleRollCall)
			else
				endRollCall(false, "hết pha Night") -- vào boss, hết đêm: huỷ điểm danh đang dở, không phạt
			end
		end)
		if nightState:GetAttribute("Phase") == "Night" then
			task.defer(schedule)
			task.defer(scheduleRollCall)
		end
	end
end

return EventDirector
