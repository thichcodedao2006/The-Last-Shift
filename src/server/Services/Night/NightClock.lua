--!strict
-- Services/Night/NightClock (cụm K4 Luật của đêm)
-- Đồng hồ trực ca 0h → 6h (GDD 4.2, 4.5). Giờ tính bằng phút game 0–360.
--
-- Luật chính:
--   - Tự chạy: 0h → 6h trong Config.Clock.RealMinutes phút thật; xong hết task thì chạy ×4,
--     nhưng về tốc độ thường trong 30 phút game trước mốc sự kiện chưa diễn ra.
--   - Advance(min): nhảy giờ (mỗi task xong +18). Đi qua mốc sự kiện thì dừng đúng mốc,
--     phần dư bỏ, phát MarkReached. Đang Hold thì không nhảy (task vẫn được tính ở TaskService).
--   - Tới 5h mà thiếu task tối thiểu thì khóa ở 5h; khóa quá 4 phút thì Báo động.
--     Đủ task thì mở khóa, tắt Báo động.
--   - Tới 6h phát Dawn rồi dừng.
--
-- Lệnh debug: /debug clock [skip <phút> | set <phút> | lock on|off | hold | release]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local NightClock = {}

NightClock.HourChanged = Signal.new() :: Signal.Signal<number> -- giờ mới 1–6, phát cho từng giờ đi qua
NightClock.MarkReached = Signal.new() :: Signal.Signal<number> -- phút game của mốc
NightClock.Locked = Signal.new() :: Signal.Signal<()>
NightClock.Alarm = Signal.new() :: Signal.Signal<()>
NightClock.Dawn = Signal.new() :: Signal.Signal<()>

local CLOCK = Config.Clock
local GAME_MINUTES_PER_SECOND = CLOCK.GameMinutes / (CLOCK.RealMinutes * 60)
local DEBUG_HOLD = "debug"

local Services: any
local nightState: Folder

local now = 0 -- phút game hiện tại, có phần lẻ
local marks: { number } = {} -- mốc sự kiện của đêm này, tăng dần
local firedMarks: { [number]: boolean } = {}
local holds: { [string]: boolean } = {} -- lý do đang dừng đồng hồ
local locked = false
local lockedAt = 0 -- os.clock() lúc bắt đầu khóa
local alarm = false
local dawn = false
local debugTasksMissing: boolean? = nil -- nil: hỏi TaskService; true/false: lệnh debug ép thiếu/đủ task

-- Ghi Attribute Clock khi sang phút game mới (giá trị nguyên 0–360)
local function writeClock()
	local minute = math.floor(now)
	if nightState:GetAttribute("Clock") ~= minute then
		nightState:SetAttribute("Clock", minute)
	end
end

local function tasksMissing(): boolean
	if debugTasksMissing ~= nil then
		return debugTasksMissing
	end
	local done, minimum = Services.TaskService.Progress()
	return done < minimum
end

local function allTasksDone(): boolean
	if debugTasksMissing == true then
		return false
	end
	local done, _, total = Services.TaskService.Progress()
	return total > 0 and done >= total -- stub trả 0, 0, 0 thì không tính là xong hết
end

-- Còn mốc chưa diễn ra trong 30 phút game tới không (để tắt chạy nhanh)
local function nearUpcomingMark(): boolean
	for _, mark in marks do
		if not firedMarks[mark] and now < mark and now >= mark - CLOCK.NormalSpeedBeforeMarkMinutes then
			return true
		end
	end
	return false
end

local function speedMultiplier(): number
	if allTasksDone() and not nearUpcomingMark() then
		return CLOCK.FastForwardMultiplier
	end
	return 1
end

local function setAlarm(on: boolean)
	if alarm == on then
		return
	end
	alarm = on
	nightState:SetAttribute("Alarm", on)
	Services.MonsterAI.SetMode(if on then "Alarm" else "Normal")
	if on then
		NightClock.Alarm:Fire()
	end
end

local function setLocked(on: boolean)
	if locked == on then
		return
	end
	locked = on
	lockedAt = os.clock()
	nightState:SetAttribute("Locked", on)
	if on then
		NightClock.Locked:Fire()
	else
		setAlarm(false)
	end
end

-- Mở khóa khi đã đủ task tối thiểu
local function refreshLock()
	if locked and not tasksMissing() then
		setLocked(false)
	end
end

-- Dời đồng hồ tới `target`, áp luật mốc sự kiện, khóa 5h và 6h. Dùng chung cho chạy tự nhiên và Advance.
local function moveTo(target: number)
	local from = now

	-- Luật 1 + 2 (GDD 4.5): đi qua mốc (trước < mốc <= mới) thì dừng đúng mốc, phần dư bỏ
	local reachedMark: number? = nil
	for _, mark in marks do
		if not firedMarks[mark] and from < mark and mark <= target then
			target = mark
			reachedMark = mark
			break
		end
	end

	-- Khóa 5h: thiếu task tối thiểu thì không vượt qua 5h
	local lockHere = false
	if from < CLOCK.LockAtMinute and CLOCK.LockAtMinute <= target and tasksMissing() then
		target = CLOCK.LockAtMinute
		lockHere = true
		reachedMark = if reachedMark and reachedMark <= target then reachedMark else nil
	end

	now = math.min(target, CLOCK.GameMinutes)
	writeClock()

	for hour = math.floor(from / 60) + 1, math.floor(now / 60) do
		NightClock.HourChanged:Fire(hour)
	end
	if reachedMark then
		firedMarks[reachedMark] = true
		NightClock.MarkReached:Fire(reachedMark)
	end
	if lockHere then
		setLocked(true)
	end
	if now >= CLOCK.GameMinutes and not dawn then
		dawn = true
		NightClock.Dawn:Fire()
	end
end

local function onHeartbeat(dt: number)
	if dawn then
		return
	end
	if locked then
		refreshLock()
		if locked and not alarm and os.clock() - lockedAt >= CLOCK.AlarmAfterLockSeconds then
			setAlarm(true)
		end
		return -- đang khóa thì giờ không chạy
	end
	if next(holds) ~= nil then
		return
	end
	moveTo(now + GAME_MINUTES_PER_SECOND * speedMultiplier() * dt)
end

-- Đặt giờ thẳng (chỉ cho debug): không phát signal, các mốc sau giờ mới được tính lại là chưa diễn ra
local function setNow(minute: number)
	now = math.clamp(minute, 0, CLOCK.GameMinutes)
	for _, mark in marks do
		firedMarks[mark] = mark <= now
	end
	dawn = now >= CLOCK.GameMinutes
	if now < CLOCK.LockAtMinute then
		setLocked(false)
	end
	writeClock()
end

local function formatTime(minute: number): string
	return string.format("%02d:%02d", minute // 60, math.floor(minute % 60))
end

local function printStatus()
	local holdList: { string } = {}
	for reason in holds do
		table.insert(holdList, reason)
	end
	print(
		`[NightClock] Đêm {nightState:GetAttribute("Night")} · {formatTime(now)} ({string.format("%.1f", now)})`
			.. ` · tốc độ ×{speedMultiplier()} · khóa: {locked} ({string.format("%.1f", NightClock.LockedMinutes())} phút)`
			.. ` · báo động: {alarm} · dừng: {if #holdList > 0 then table.concat(holdList, ", ") else "không"}`
			.. ` · thiếu task: {tasksMissing()}`
	)
end

-- /debug clock [skip <phút> | set <phút> | lock on|off | hold | release]
local function clockCommand(_p: Player, ...: string)
	local action, value = ...
	if action == nil then
		printStatus()
		return
	end

	if action == "skip" or action == "set" then
		local minutes = tonumber(value)
		if minutes == nil then
			error(`Cách dùng: /debug clock {action} <phút>`)
		end
		if action == "skip" then
			NightClock.Advance(minutes)
		else
			setNow(minutes)
		end
	elseif action == "lock" then
		if value ~= "on" and value ~= "off" then
			error("Cách dùng: /debug clock lock on|off")
		end
		debugTasksMissing = value == "on" -- on: giả lập thiếu task tối thiểu
		refreshLock()
	elseif action == "hold" then
		NightClock.Hold(DEBUG_HOLD)
	elseif action == "release" then
		NightClock.Release(DEBUG_HOLD)
	else
		error("Cách dùng: /debug clock [skip <phút> | set <phút> | lock on|off | hold | release]")
	end
	printStatus()
end

function NightClock.Init(services)
	Services = services
	nightState = Instance.new("Folder")
	nightState.Name = "NightState"
	nightState:SetAttribute("Night", 1)
	nightState:SetAttribute("Clock", 0)
	nightState:SetAttribute("Locked", false)
	nightState:SetAttribute("Alarm", false)
	nightState:SetAttribute("TasksDone", 0)
	nightState:SetAttribute("TasksMin", 0)
	nightState:SetAttribute("TasksTotal", 0)
	nightState.Parent = ReplicatedStorage
end

function NightClock.Start()
	local night = Services.NightDirector.Night()
	nightState:SetAttribute("Night", night)
	marks = {}
	for _, mark in CLOCK.MarksByNight[night] or {} do
		table.insert(marks, mark)
	end
	table.sort(marks)

	-- Mỗi task xong: mở khóa nếu đã đủ task tối thiểu, rồi +18 phút
	Services.TaskService.TaskDone:Connect(function()
		refreshLock()
		NightClock.Advance(Config.Task.MinutesPerTask)
		-- (Thành 17/12) Xong task cuối của đêm có JumpOnAllDoneByNight: nhảy thẳng tới mốc đó (Đêm 1: 5h, vào pha
		-- chạy về nhà an toàn); đồng hồ đã qua mốc thì giữ nguyên
		local jump = (CLOCK.JumpOnAllDoneByNight or {})[Services.NightDirector.Night()]
		if jump and allTasksDone() and now < jump and not dawn then
			print(`[NightClock] Xong hết task: nhảy {formatTime(now)} → {formatTime(jump)}`)
			setNow(jump)
		end
	end)

	Services.DebugService.Register("clock", clockCommand)

	-- Đồng hồ chạy ngay khi server khởi động; NightDirector dùng Hold/Release để dừng hay cho chạy
	RunService.Heartbeat:Connect(onHeartbeat)
end

-- API công khai (docs/contracts.md)

function NightClock.Now(): number
	return now
end

function NightClock.Advance(min: number)
	if min <= 0 or dawn or locked or next(holds) ~= nil then
		return -- GDD 4.5 luật 3: đồng hồ đứng thì task xong vẫn tính nhưng không nhảy giờ
	end
	moveTo(now + min)
end

function NightClock.Hold(reason: string)
	holds[reason] = true
end

function NightClock.Release(reason: string)
	holds[reason] = nil
end

-- Thêm một mốc sự kiện cho đêm đang chạy (EventDirector: giờ cúp điện). Đồng hồ dừng đúng mốc và về tốc độ
-- thường trước mốc như mốc trong Config. Mốc đã qua thì bỏ qua. NightClock.Reset xoá mốc thêm vào.
function NightClock.AddMark(min: number)
	if min <= now or table.find(marks, min) then
		return
	end
	table.insert(marks, min)
	table.sort(marks)
	firedMarks[min] = nil
end


-- Bắt đầu đêm mới: về 0h, nạp mốc sự kiện của đêm `night`. Chỉ NightDirector gọi, lúc đồng hồ đang Hold
function NightClock.Reset(night: number)
	nightState:SetAttribute("Night", night)
	marks = {}
	firedMarks = {}
	for _, mark in CLOCK.MarksByNight[night] or {} do
		table.insert(marks, mark)
	end
	table.sort(marks)
	setLocked(false)
	setAlarm(false)
	dawn = false
	now = 0
	writeClock()
end

-- Số phút thật đã bị khóa ở 5h (0 khi không khóa). Detection dùng: mỗi phút dễ bị phát hiện hơn 20%
function NightClock.LockedMinutes(): number
	if not locked then
		return 0
	end
	return (os.clock() - lockedAt) / 60
end

return NightClock
