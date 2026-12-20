--!strict
-- Services/Night/NightSummary (cụm K4 Luật của đêm) · số liệu tổng kết đêm (GDD 9.3, 20/12)
-- Gom số liệu trong đêm từ signal và Attribute công khai, hết đêm (NightDirector.Ended) ghi một chuỗi JSON vào
-- NightState.Summary cho màn tổng kết (Controllers/Presentation/EndTransition) đọc. Không đổi luật chơi.
--   Cả nhóm: giờ game lúc hết, phút thật đã chơi, số người, task xong/tổng, khoá 5h (bao lâu), Báo động,
--            cúp điện (lúc mấy giờ, trạm nào, sửa sau bao lâu hay tối tới sáng), điểm danh (bao nhiêu người lỡ).
--   Từng người: task làm bước cuối, task giúp, lần bị dí, lần bị bắt, lần cứu bạn, sanity cuối đêm, role, lỡ điểm danh.
-- Chưa có: seed bốc task (TaskService chưa có API; seed vẫn in trong Output, dòng [TaskService]).
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

local NightSummary = {}

type PlayerStats = { tasks: number, helped: number, chased: number, caught: number, revives: number }

local services: { [string]: any } = {}
local nightState: Instance? = nil

local startedAt = 0 -- os.clock() lúc vào ca
local stats: { [Player]: PlayerStats } = {}
local lockStartedAt: number? = nil
local lockSeconds = 0
local wasLocked = false
local alarm = false
local powerCutMinute: number? = nil
local powerCutAt: number? = nil -- os.clock() lúc cúp
local powerStation: string? = nil
local powerFixSeconds: number? = nil
local powerDead = false
local rollCallHappened = false

local function statsOf(p: Player): PlayerStats
	local s = stats[p]
	if s == nil then
		s = { tasks = 0, helped = 0, chased = 0, caught = 0, revives = 0 }
		stats[p] = s
	end
	return s
end

local function clockMinute(): number
	local state = nightState
	local minute = state and state:GetAttribute("Clock")
	return if typeof(minute) == "number" then minute else 0
end

local function reset()
	startedAt = os.clock()
	stats = {}
	lockStartedAt = nil
	lockSeconds = 0
	wasLocked = false
	alarm = false
	powerCutMinute = nil
	powerCutAt = nil
	powerStation = nil
	powerFixSeconds = nil
	powerDead = false
	rollCallHappened = false
	if nightState then
		nightState:SetAttribute("Summary", nil)
	end
end

local function onEnded(result: Types.NightResult)
	if lockStartedAt then
		lockSeconds += os.clock() - lockStartedAt
		lockStartedAt = nil
	end
	local _done, _minimum, total = services.TaskService.Progress()
	local survivors: { [Player]: boolean } = {}
	for _, p in result.Survivors do
		survivors[p] = true
	end
	local list: { { [string]: any } } = {}
	local missedRollCall = 0
	for _, p in services.NightDirector.Players() do
		local s = statsOf(p)
		local sanity = p:GetAttribute("Sanity")
		local missed = p:GetAttribute("RollCallMissedAt") ~= nil
		if missed then
			missedRollCall += 1
		end
		table.insert(list, {
			name = p.DisplayName,
			userId = p.UserId,
			role = p:GetAttribute("Role") or "",
			state = p:GetAttribute("State") or "",
			survived = survivors[p] == true,
			tasks = s.tasks,
			helped = s.helped,
			chased = s.chased,
			caught = s.caught,
			revives = s.revives,
			sanity = if typeof(sanity) == "number" then math.floor(sanity + 0.5) else nil,
			missedRollCall = missed,
		})
	end
	table.sort(list, function(a, b)
		return a.tasks > b.tasks or (a.tasks == b.tasks and a.userId < b.userId)
	end)

	local summary = {
		night = result.Night,
		won = result.Won,
		reason = result.Reason,
		clock = clockMinute(),
		seconds = math.floor(os.clock() - startedAt),
		players = #list,
		tasksDone = result.TasksDone,
		tasksTotal = total,
		locked = wasLocked,
		lockSeconds = math.floor(lockSeconds),
		alarm = alarm,
		power = if powerCutMinute
			then {
				minute = powerCutMinute,
				station = powerStation or "?",
				fixSeconds = if powerFixSeconds then math.floor(powerFixSeconds) else nil,
				dead = powerDead,
			}
			else nil,
		rollCall = if rollCallHappened then { missed = missedRollCall } else nil,
		list = list,
		date = os.date("!%Y-%m-%d %H:%M UTC"),
		server = string.sub(game.JobId, 1, 8),
	}
	local ok, json = pcall(HttpService.JSONEncode, HttpService, summary)
	if ok and nightState then
		nightState:SetAttribute("Summary", json)
	elseif not ok then
		warn(`[NightSummary] Không ghi được tổng kết: {json}`)
	end
end

local function watchNightState(state: Instance)
	state:GetAttributeChangedSignal("Phase"):Connect(function()
		if state:GetAttribute("Phase") == "Night" then
			reset()
		end
	end)
	state:GetAttributeChangedSignal("Locked"):Connect(function()
		local on = state:GetAttribute("Locked") == true
		if on and lockStartedAt == nil then
			wasLocked = true
			lockStartedAt = os.clock()
		elseif not on and lockStartedAt then
			lockSeconds += os.clock() - lockStartedAt
			lockStartedAt = nil
		end
	end)
	state:GetAttributeChangedSignal("Alarm"):Connect(function()
		if state:GetAttribute("Alarm") == true then
			alarm = true
		end
	end)
	-- Cúp điện (EventDirector): PowerStation có giá trị lúc cúp
	state:GetAttributeChangedSignal("PowerStation"):Connect(function()
		local station = state:GetAttribute("PowerStation")
		if typeof(station) == "string" and powerCutAt == nil then
			powerStation = station
			powerCutMinute = clockMinute()
			powerCutAt = os.clock()
		end
	end)
	state:GetAttributeChangedSignal("PowerFixedAt"):Connect(function()
		if state:GetAttribute("PowerFixedAt") ~= nil and powerCutAt then
			powerFixSeconds = os.clock() - powerCutAt
		end
	end)
	state:GetAttributeChangedSignal("PowerDead"):Connect(function()
		if state:GetAttribute("PowerDead") == true then
			powerDead = true
		end
	end)
	state:GetAttributeChangedSignal("RollCallBy"):Connect(function()
		if state:GetAttribute("RollCallBy") ~= nil then
			rollCallHappened = true
		end
	end)
end

function NightSummary.Init(s: { [string]: any })
	services = s
end

function NightSummary.Start()
	services.TaskService.TaskDone:Connect(function(_taskId: string, finisher: Player, helpers: { Player })
		statsOf(finisher).tasks += 1
		for _, p in helpers do
			if p ~= finisher then
				statsOf(p).helped += 1
			end
		end
	end)
	services.MonsterAI.ChaseStarted:Connect(function(_monster: Model, p: Player)
		statsOf(p).chased += 1
	end)
	services.MonsterAI.Caught:Connect(function(_monster: Model, p: Player)
		statsOf(p).caught += 1
	end)
	services.KnockdownService.Revived:Connect(function(_p: Player, by: Player?, _how: string)
		if by then
			statsOf(by).revives += 1
		end
	end)
	services.NightDirector.Ended:Connect(onEnded)

	local state = ReplicatedStorage:WaitForChild("NightState", 10)
	if state then
		nightState = state
		watchNightState(state)
		if state:GetAttribute("Phase") == "Night" then
			reset()
		end
	else
		warn("[NightSummary] Không thấy ReplicatedStorage.NightState")
	end
end

return NightSummary
