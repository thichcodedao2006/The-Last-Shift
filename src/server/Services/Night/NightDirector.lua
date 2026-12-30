--!strict
-- Nối các cụm thành một đêm. Ghi NightState.Phase:
--   Waiting : đồng hồ đứng (Hold). Chờ đủ người (teleport data; Studio thì Config.Dev) rồi thêm
--             Config.Night.FullStartSeconds, hoặc đã có người mà quá Config.Night.WaitPlayersSeconds.
--   Night   : chốt danh sách người, NightClock.Reset, bốc task, đầy sanity, đưa mọi người về nhà bảo vệ 41
--             (SpawnLocation). Chờ StartDelaySeconds rồi cho đồng hồ chạy và thả quái ở mỗi khu có task.
--   Gate    : 6h (NightClock.Dawn) hủy task dở, ghi NightState.GateOpenUntil (giờ server), mở cổng GateOpenSeconds.
--             Đêm chạy về nhà an toàn (Config.Night.RunHomeByNight, Đêm 1): không mở cổng. 5h: NightState.RunHome = true,
--             mọi Guard dí người gần nhất (mỗi người tối đa 1 Guard). Mọi người còn sống vào khu an toàn bất kỳ → thắng
--             "SafeHome", cả nhóm mở đêm sau; 6h: ai trong khu an toàn sống sót và mở đêm sau, không ai thì thua "NotHome".
--   Boss    : (Tiến 19/12, Config.Night.BossByNight, Đêm 2) thay cho Gate. Từ 5h30 (xong hết task thì đồng hồ nhảy
--             tới) NightState.Assemble = khu tập hợp; mọi người còn sống tới đó, hoặc tới 6h, thì dọn quái, giữ đồng hồ,
--             gọi BossService.Start. BossService.Ended: thắng "BossWin" (sống sót = người đã qua cổng), thua cả các
--             lượt "BossLost".
--   Ended   : xét thắng thua, dọn quái, ghi NightState.Result/ResultReason, in tổng kết, phát Ended(result).
-- Thắng thua (GDD 2.2):
--   - Mọi người của đêm đều Dead (hết sanity) → thua "AllDead", ở bất kỳ lúc nào.
--   - Hết giờ mở cổng: ai còn sống và đứng trong SafeZone có Exit (41, 42) là sống sót; có ít nhất 1 người → thắng "Escaped".
--     Mọi người còn sống đều đã ở cổng thì kết thúc sớm, không chờ hết giờ.
--   - Không ai ở cổng: Config.Night.NoneAtGateWins (chờ Design câu hỏi 4) → "NoneAtGate".
--   - Mọi người rời trận → thua "Empty".
-- Chưa có lobby nên tổng kết chỉ in kết quả.
--
-- Lệnh debug: /debug night                → phase, đêm, người chơi, giờ cổng còn lại
--             /debug night start          → bỏ qua chờ đủ người
--             /debug start                → như trên, gõ cho nhanh
--             /debug night dawn           → mở cổng ngay (bỏ qua đồng hồ); đêm chạy về nhà: kết thúc như 6h
--             /debug night boss           → đêm có boss: vào đánh boss ngay với ai còn sống
--             /debug night run            → đêm chạy về nhà an toàn: bắt đầu ngay (Guard dí, như 5h)
--             /debug night end win|lose   → kết thúc đêm ngay
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

type Phase = "Waiting" | "Night" | "Gate" | "Boss" | "Ended"

local NightDirector = {}

NightDirector.Ended = Signal.new() :: Signal.Signal<Types.NightResult>

local HOLD = "director" -- lý do Hold đồng hồ của NightDirector
local CHECK_SECONDS = 0.5

local services: { [string]: any } = {}
local nightState: Instance = nil :: any
local phase: Phase = "Waiting"
local night = Config.Dev.Night
local expected = Config.Dev.Players -- số người chờ trước khi bắt đầu
local joinDataRead = false
local roster: { Player } = {} -- người của đêm, chốt lúc bắt đầu; vào muộn không tính
local forceStart = false
local gateEndsAt = 0 -- workspace:GetServerTimeNow() lúc đóng cổng

-- Teleport data của người vào đầu tiên: { Night, Players }. Không có thì Config.Dev (C1.2)
local function readJoinData(p: Player)
	if joinDataRead then
		return
	end
	joinDataRead = true
	local data = (p:GetJoinData() :: any).TeleportData
	if typeof(data) == "table" then
		local n = data.Night
		local count = data.Players
		if typeof(n) == "number" and Config.Task.MinByNight[n] then
			night = n
		end
		if typeof(count) == "number" and count >= 1 then
			expected = count
		end
		print(`[NightDirector] Teleport data: Đêm {night}, chờ {expected} người`)
	elseif RunService:IsStudio() then
		print(`[NightDirector] Studio, không có teleport data: Đêm {night}, chờ {expected} người (Config.Dev)`)
	else
		warn(`[NightDirector] Không có teleport data, dùng Config.Dev: Đêm {night}, chờ {expected} người`)
	end
	-- Place chỉ dùng cho một đêm (demo_02 = Đêm 2): Attribute DemCoDinh trên Workspace thắng teleport data và Config.Dev
	local fixed = workspace:GetAttribute("DemCoDinh")
	if typeof(fixed) == "number" and Config.Task.MinByNight[fixed] then
		night = fixed
		print(`[NightDirector] Place khoá Đêm {night} (Workspace.DemCoDinh)`)
	end
end

local function setPhase(new: Phase)
	phase = new
	nightState:SetAttribute("Phase", new)
	print(`[NightDirector] Đêm {night}: {new}`)
end

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Người của đêm còn trong trận và chưa Dead
local function alivePlayers(): { Player }
	local list = {}
	for _, p in roster do
		if p.Parent ~= nil and services.PlayerState.Get(p) ~= "Dead" then
			table.insert(list, p)
		end
	end
	return list
end

local function atGate(p: Player): boolean
	local root = rootOf(p)
	if root == nil then
		return false
	end
	local _, exit = services.WorldService.SafeAt(root.Position)
	return exit
end

-- Kết thúc đêm ---------------------------------------------------------------

-- unlocked: người được mở đêm sau (nil: mọi người của đêm, NightProgress)
local function endNight(won: boolean, reason: string, survivors: { Player }, unlocked: { Player }?)
	if phase == "Ended" then
		return
	end
	setPhase("Ended")
	services.NightClock.Hold(HOLD)

	local done, minimum = services.TaskService.Progress()
	local result: Types.NightResult = {
		Night = night,
		Won = won,
		Reason = reason,
		Survivors = survivors,
		TasksDone = done,
		TasksMin = minimum,
		Unlocked = unlocked,
	}

	for _, model in services.MonsterAI.All() do
		model:Destroy()
	end
	nightState:SetAttribute("GateOpenUntil", nil)
	nightState:SetAttribute("RunHome", nil)
	nightState:SetAttribute("Result", if won then "Won" else "Lost")
	nightState:SetAttribute("ResultReason", reason)

	-- Tổng kết (chưa có lobby: chỉ in)
	local names = {}
	for _, p in survivors do
		table.insert(names, p.Name)
	end
	print(`[NightDirector] ===== TỔNG KẾT ĐÊM {night} =====`)
	print(`[NightDirector]   Kết quả: {if won then "THẮNG" else "THUA"} ({reason})`)
	print(
		`[NightDirector]   Sống sót: {#survivors}/{#roster}`
			.. (if #names > 0 then ": " .. table.concat(names, ", ") else "")
	)
	print(`[NightDirector]   Task: {done} xong / {minimum} tối thiểu`)
	services.TelemetryService.Log("NightEnded", {
		night = night,
		won = won,
		reason = reason,
		survivors = #survivors,
		players = #roster,
		tasksDone = done,
		tasksMin = minimum,
	})
	NightDirector.Ended:Fire(result)
end

-- Thua: cả nhóm hết sanity, hoặc mọi người rời trận
local function checkLose()
	if phase ~= "Night" and phase ~= "Gate" then
		return
	end
	local present = 0
	for _, p in roster do
		if p.Parent ~= nil then
			present += 1
		end
	end
	if present == 0 then
		endNight(false, "Empty", {})
	elseif #alivePlayers() == 0 then
		endNight(false, "AllDead", {})
	end
end

-- Xét cổng. final: hết giờ mở cổng. Chưa hết giờ thì chỉ kết thúc sớm khi mọi người còn sống đều đã ở cổng
local function checkGate(final: boolean)
	local alive = alivePlayers()
	local survivors = {}
	for _, p in alive do
		if atGate(p) then
			table.insert(survivors, p)
		end
	end
	if #alive > 0 and #survivors == #alive then
		endNight(true, "Escaped", survivors)
	elseif final then
		if #survivors > 0 then
			endNight(true, "Escaped", survivors)
		else
			endNight(Config.Night.NoneAtGateWins, "NoneAtGate", {})
		end
	end
end

-- Chạy về nhà an toàn (Thành 17/12, Config.Night.RunHomeByNight) ----------------------------------
-- 5h (đồng hồ không bị khoá thiếu task): mọi Guard dí người gần nhất, mỗi người tối đa 1 Guard; NightState.RunHome
-- = true để HUD báo chạy về. Mọi người còn sống vào khu an toàn bất kỳ thì thắng; 6h ai ở ngoài là thua.
local runHomeStarted = false
local chaserOf: { [Model]: Player } = {} -- Guard → người được giao dí
local nextAssignAt = 0

local function runHomeNight(): boolean
	return Config.Night.RunHomeByNight[night] == true
end

local function isHome(p: Player): boolean
	local root = rootOf(p)
	return root ~= nil and services.WorldService.IsSafe(root.Position)
end

-- Gán Guard rảnh cho người còn ở ngoài chưa có Guard dí: cặp gần nhau nhất trước. Guard khác lỡ dí trùng người
-- đã có Guard thì cho bỏ dí, về tuyến.
local function assignChasers()
	local outside: { [Player]: boolean } = {}
	for _, p in alivePlayers() do
		if not isHome(p) and services.PlayerState.Get(p) ~= "Downed" then -- người gục thì Guard thả ra, dí người khác
			outside[p] = true
		end
	end
	local guards: { Model } = {}
	for _, model in services.MonsterAI.All() do
		if model.Parent ~= nil and model:GetAttribute("Kind") == "Guard" then
			table.insert(guards, model)
		end
	end
	-- Giữ cặp còn đang dí đúng người; bỏ cặp đã hết (người về tới, chết, Guard bắt xong / mất dấu)
	local taken: { [Player]: Model } = {}
	for model, p in chaserOf do
		if model.Parent == nil or not outside[p] or services.MonsterAI.TargetOf(model) ~= p or taken[p] then
			chaserOf[model] = nil
		else
			taken[p] = model
		end
	end
	-- Guard ngoài danh sách tự thấy và dí người đã có Guard: bỏ dí
	for _, model in guards do
		local target = services.MonsterAI.TargetOf(model)
		if chaserOf[model] == nil and target and taken[target] then
			services.MonsterAI.GiveUp(model, "chạy về nhà an toàn: người đã có Guard dí")
		elseif chaserOf[model] == nil and target and outside[target] then
			chaserOf[model] = target -- tự dí người chưa có ai: nhận luôn
			taken[target] = model
			services.MonsterAI.SetRelentless(model, true)
		end
	end
	-- Ghép cặp mới
	local candidates: { { model: Model, p: Player, d: number } } = {}
	for _, model in guards do
		if chaserOf[model] == nil and services.MonsterAI.TargetOf(model) == nil then
			local here = model:GetPivot().Position
			for p in outside do
				local root = rootOf(p)
				if taken[p] == nil and root then
					table.insert(candidates, { model = model, p = p, d = (root.Position - here).Magnitude })
				end
			end
		end
	end
	table.sort(candidates, function(a, b)
		return a.d < b.d
	end)
	for _, pair in candidates do
		if chaserOf[pair.model] == nil and taken[pair.p] == nil then
			if services.MonsterAI.Hunt(pair.model, pair.p, true) then
				services.MonsterAI.SetRelentless(pair.model, true) -- dí không ngừng tới khi người đó về nhà an toàn / gục
				chaserOf[pair.model] = pair.p
				taken[pair.p] = pair.model
			end
		end
	end
end

local function startRunHome()
	if runHomeStarted then
		return
	end
	runHomeStarted = true
	nightState:SetAttribute("RunHome", true)
	print(`[NightDirector] Đêm {night}: 5h, Guard dí, chạy về nhà an toàn!`)
	assignChasers()
end

-- Kết thúc kiểu chạy về nhà. final: tới 6h
local function finishRunHome(final: boolean)
	local alive = alivePlayers()
	local home = {}
	for _, p in alive do
		if isHome(p) then
			table.insert(home, p)
		end
	end
	if #alive > 0 and #home == #alive then
		endNight(true, "SafeHome", home) -- mọi người còn sống về tới: cả nhóm mở đêm sau
	elseif final then
		if #home > 0 then
			endNight(true, "SafeHome", home, home) -- 6h: chỉ ai về tới mới sống sót và mở đêm sau
		else
			endNight(false, "NotHome", {})
		end
	end
end

local function stepRunHome()
	if phase ~= "Night" or not runHomeNight() then
		return
	end
	if not runHomeStarted then
		local clock = nightState:GetAttribute("Clock")
		if type(clock) == "number" and clock >= Config.Night.RunHomeMinute and nightState:GetAttribute("Locked") ~= true then
			startRunHome()
		end
		return
	end
	local now = os.clock()
	if now >= nextAssignAt then
		nextAssignAt = now + Config.Night.RunHomeAssignSeconds
		assignChasers()
	end
	finishRunHome(false)
end

-- Guard ra muộn (Thành 17/12, Config.Night.LateSpawns): xong đủ AfterTasks task thì thả thêm một con ở khu Zone
-- (khu riêng, không có task, vd tuyến quanh sân cờ Đêm 1)
local lateSpawned: { [number]: boolean } = {}

local function stepLateSpawns()
	local list = (Config.Night.LateSpawns or {})[night]
	if phase ~= "Night" or list == nil then
		return
	end
	local kind = Config.Night.MonsterByNight[night]
	local done = services.TaskService.Progress()
	for i, entry in list do
		if not lateSpawned[i] and kind and done >= entry.AfterTasks then
			lateSpawned[i] = true
			local model = services.MonsterAI.Spawn(kind, entry.Zone)
			local route = if model then model:GetAttribute("Route") else nil
			print(`[NightDirector] Xong {done} task: thả thêm {kind} khu {entry.Zone} ({route or "lỗi"})`)
		end
	end
end

-- Đêm có boss (Tiến 19/12, Config.Night.BossByNight) ---------------------------------------------

local bossStarted = false

local function bossNight(): boolean
	return (Config.Night.BossByNight or {})[night] == true
end

local function atAssembly(p: Player): boolean
	local root = rootOf(p)
	if root == nil then
		return false
	end
	local id = services.WorldService.SafeAt(root.Position)
	return id ~= nil and tostring(id) == tostring(Config.Night.BossAssemblyZone)
end

local function startBoss(list: { Player })
	if bossStarted or phase ~= "Night" then
		return
	end
	bossStarted = true
	setPhase("Boss")
	services.NightClock.Hold(HOLD)
	services.TaskService.CancelUnfinished()
	for _, model in services.MonsterAI.All() do
		model:Destroy()
	end
	nightState:SetAttribute("Assemble", nil)
	nightState:SetAttribute("AssembleCount", nil)
	nightState:SetAttribute("AssembleTotal", nil)
	print(`[NightDirector] Đêm {night}: vào đánh boss với {#list} người`)
	services.BossService.Start(list)
	if not services.BossService.IsRunning() then
		endNight(false, "BossLost", {}) -- không vào được trận (vd không ai còn trong server)
	end
end

-- Từ 5h30: báo khu tập hợp, đủ người thì vào boss
local function stepBossAssembly()
	if phase ~= "Night" or not bossNight() then
		return
	end
	local clock = nightState:GetAttribute("Clock")
	if type(clock) ~= "number" or clock < Config.Night.BossAssemblyMinute or nightState:GetAttribute("Locked") == true then
		return
	end
	local alive = alivePlayers()
	local here = 0
	for _, p in alive do
		if atAssembly(p) then
			here += 1
		end
	end
	nightState:SetAttribute("Assemble", tostring(Config.Night.BossAssemblyZone))
	nightState:SetAttribute("AssembleCount", here)
	nightState:SetAttribute("AssembleTotal", #alive)
	if #alive > 0 and here == #alive then
		startBoss(alive)
	end
end

-- 6h: hủy task dở, mở cổng (đêm chạy về nhà an toàn thì kết thúc luôn; đêm có boss thì vào boss luôn)
local function openGate()
	if phase ~= "Night" then
		return
	end
	if bossNight() then
		startBoss(alivePlayers())
		return
	end
	if runHomeNight() then
		finishRunHome(true)
		return
	end
	setPhase("Gate")
	services.TaskService.CancelUnfinished()
	gateEndsAt = workspace:GetServerTimeNow() + Config.Clock.GateOpenSeconds
	nightState:SetAttribute("GateOpenUntil", gateEndsAt)
end

-- Bắt đầu đêm ---------------------------------------------------------------

-- Chặn 2 khung cửa nhà bảo vệ 41 lúc chờ đủ người
local DOORWAY_NAMES = { "CuaChinh", "CuaSau_Moi" }
local doorBlockers: { BasePart } = {}

local function blockGuardHouseDoors()
	local house = workspace:FindFirstChild("41_NhaBaoVe", true)
	local doors = house and house:FindFirstChild("Cua")
	if doors == nil then
		warn("[NightDirector] Không tìm thấy 41_NhaBaoVe/Cua để chặn cửa lúc chờ")
		return
	end
	for _, name in DOORWAY_NAMES do
		local frame = doors:FindFirstChild(name)
		if frame and frame:IsA("Model") then
			local cf, size = frame:GetBoundingBox()
			local blocker = Instance.new("Part")
			blocker.Name = "ChanCuaLucCho"
			blocker.Anchored = true
			blocker.CanCollide = true
			blocker.CanQuery = false -- không chặn tia nhìn và tương tác
			blocker.CanTouch = false
			blocker.Transparency = 1
			blocker.CFrame = cf
			blocker.Size = Vector3.new(size.X, size.Y, math.max(size.Z, 2))
			blocker.Parent = frame
			table.insert(doorBlockers, blocker)
		end
	end
end

-- Cửa khoá lúc chờ đủ người (Thành 17/12): Model cửa (tag Door) có Attribute KhoaLucCho = đêm ("2", "1,2")
-- thì lúc chờ đóng lại và khoá (Locked); vào ca mở khoá. Vd cửa chính căng tin 33 (chỗ chờ Đêm 2).
local lobbyLocked: { Instance } = {}

local function lockLobbyDoors()
	for _, door in CollectionService:GetTagged("Door") do
		local value = door:GetAttribute("KhoaLucCho")
		if value == nil or not door:IsDescendantOf(workspace) or door:GetAttribute("Locked") == true then
			continue
		end
		local tonight = false
		for token in string.gmatch(tostring(value), "[^,%s]+") do
			if tonumber(token) == night then
				tonight = true
			end
		end
		if tonight then
			services.DoorService.Close(door)
			door:SetAttribute("Locked", true)
			table.insert(lobbyLocked, door)
		end
	end
	if #lobbyLocked > 0 then
		print(`[NightDirector] Khoá {#lobbyLocked} cửa lúc chờ (KhoaLucCho)`)
	end
end

local function openGuardHouseDoors()
	for _, blocker in doorBlockers do
		blocker:Destroy()
	end
	table.clear(doorBlockers)
	for _, door in lobbyLocked do
		if door.Parent ~= nil then
			door:SetAttribute("Locked", false)
		end
	end
	table.clear(lobbyLocked)
end

-- Ghi lên NightState cho HUD hiện "Đang đợi người chơi khác..." (K7 HUD/StartNotice):
--   WaitPlayers / WaitExpected: số người đang có / cần; WaitEndsAt: giờ server bắt đầu ca, nil khi chưa ai vào.
--   Có người vào: chờ tối đa WaitPlayersSeconds rồi bắt đầu với số người đang có.
--   Đủ người: rút còn FullStartSeconds (không kéo dài nếu còn ít hơn). Hết Waiting thì xóa cả ba.
local function waitForPlayers()
	local deadline: number? = nil
	local announced = -1
	local count = 0
	while phase == "Waiting" do
		local now = workspace:GetServerTimeNow()
		count = #Players:GetPlayers()
		if count > 0 then
			local endsAt = deadline or (now + Config.Night.WaitPlayersSeconds)
			if count >= expected then
				endsAt = math.min(endsAt, now + Config.Night.FullStartSeconds)
			end
			deadline = endsAt
			if forceStart or now >= endsAt then
				break
			end
		else
			deadline = nil -- chưa ai vào thì chưa đếm giờ chờ
		end
		nightState:SetAttribute("WaitPlayers", count)
		nightState:SetAttribute("WaitExpected", expected)
		nightState:SetAttribute("WaitEndsAt", deadline)
		if count ~= announced then
			announced = count
			print(`[NightDirector] Chờ người: {count}/{expected}`)
		end
		task.wait(CHECK_SECONDS)
	end
	nightState:SetAttribute("WaitPlayers", nil)
	nightState:SetAttribute("WaitExpected", nil)
	nightState:SetAttribute("WaitEndsAt", nil)
	if count < expected then
		warn(`[NightDirector] Bắt đầu với {count}/{expected} người`)
	end
end

-- Vật dùng ở đêm này không: Attribute Dem ("1", "1,2"); không có Dem thì dùng mọi đêm, chuỗi rỗng thì không đêm nào
local function usedTonight(instance: Instance): boolean
	local dem = instance:GetAttribute("Dem")
	if dem == nil then
		return true
	end
	for x in tostring(dem):gmatch("%d+") do
		if tonumber(x) == night then
			return true
		end
	end
	return false
end

-- Bật đúng chỗ spawn của đêm (Đêm 1 nhà bảo vệ 41, Đêm 2 căng tin 33): người hồi sinh hay vào muộn cũng ra đó.
-- Trả về SpawnLocation của đêm; không có cái nào khớp Dem thì giữ nguyên và lấy cái đầu tiên
local function spawnForNight(): SpawnLocation?
	local all: { SpawnLocation } = {}
	local tonight: { SpawnLocation } = {}
	for _, d in workspace:GetDescendants() do
		if d:IsA("SpawnLocation") then
			table.insert(all, d)
			if usedTonight(d) then
				table.insert(tonight, d)
			end
		end
	end
	if #tonight == 0 then
		if #all > 0 then
			warn(`[NightDirector] Không có SpawnLocation nào ghi Dem chứa {night}, dùng {all[1]:GetFullName()}`)
		end
		return all[1]
	end
	for _, s in all do
		s.Enabled = table.find(tonight, s) ~= nil
	end
	return tonight[1]
end

-- Tường chặn khu (Part tag Config.Night.ChanKhuTag): chặn ở đêm có trong Dem, đêm khác cho đi qua.
-- Tường luôn trong suốt; chỉ đổi CanCollide để Studio vẫn thấy được khi chỉnh
local function applyZoneBlocks()
	local on, off = 0, 0
	for _, part in CollectionService:GetTagged(Config.Night.ChanKhuTag) do
		if part:IsA("BasePart") and part:IsDescendantOf(workspace) then
			local block = usedTonight(part)
			part.CanCollide = block
			part.CanQuery = block
			part.CanTouch = false
			part.Transparency = 1
			if block then on += 1 else off += 1 end
		end
	end
	if on + off > 0 then
		print(`[NightDirector] Đêm {night}: {on} tường chặn khu bật, {off} tắt`)
	end
end

-- Hướng quay mặt lúc đứng ở chỗ spawn (góp ý 11/12 #17): nhìn về bảng giao task của đêm gần nhất (tag TaskBoard,
-- Dem chứa đêm này); không có bảng thì theo hướng của SpawnLocation. Chỉ xoay ngang, không ngước lên cúi xuống.
local function spawnFacing(spawn: SpawnLocation): CFrame
	local best: BasePart? = nil
	local bestDistance = math.huge
	for _, board in CollectionService:GetTagged("TaskBoard") do
		if board:IsA("BasePart") and board:IsDescendantOf(workspace) and usedTonight(board) then
			local d = (board.Position - spawn.Position).Magnitude
			if d < bestDistance then
				best, bestDistance = board, d
			end
		end
	end
	local look = if best then best.Position - spawn.Position else spawn.CFrame.LookVector
	look = Vector3.new(look.X, 0, look.Z)
	if look.Magnitude < 0.01 then
		return CFrame.identity
	end
	return CFrame.lookAt(Vector3.zero, look.Unit)
end

-- Đưa mọi người về SpawnLocation của đêm (Đêm 1 nhà bảo vệ 41, Đêm 2 căng tin 33), quay mặt về bảng giao task
local function gatherAtGuardHouse()
	local spawn = spawnForNight()
	if spawn == nil then
		warn("[NightDirector] Không có SpawnLocation để đưa người chơi về nhà bảo vệ")
		return
	end
	local spread = Config.Night.SpawnSpread
	local facing = spawnFacing(spawn)
	-- xếp hàng ngang theo hướng nhìn (vai kề vai), không chắn tầm nhìn của nhau
	local side = facing.RightVector
	for i, p in roster do
		local character = p.Character
		if character then
			local offset = side * (((i - 1) % 4 - 1.5) * spread) + Vector3.new(0, 3, 0)
			character:PivotTo(CFrame.new(spawn.Position + offset) * facing)
		end
	end
end

-- Mỗi khu có task: mỗi tuyến tuần tra của đêm trong khu đó một con quái (C1.4)
local function spawnMonsters()
	local kind = Config.Night.MonsterByNight[night]
	if kind == nil then
		return
	end
	local zones: { [number]: boolean } = {}
	for _, t in services.TaskService.Active() do
		if not t.done then
			zones[t.zone] = true
		end
	end
	local list = {}
	for zone in zones do
		-- Mỗi tuyến của đêm trong khu một con (khu 1 Đêm 1 có 2 tuyến thì 2 con); khu chưa có tuyến vẫn thả 1 con
		for _ = 1, math.max(1, services.MonsterAI.RouteCount(zone)) do
			local model = services.MonsterAI.Spawn(kind, zone)
			local route = if model then model:GetAttribute("Route") else nil
			table.insert(list, `khu {zone}{if model then ` ({route or "?"})` else " (lỗi)"}`)
		end
	end
	table.sort(list)
	print(`[NightDirector] Thả {kind}: {if #list > 0 then table.concat(list, ", ") else "không khu nào có task"}`)
end

local function beginNight()
	roster = Players:GetPlayers()
	setPhase("Night") -- đặt trước BuildNight để Players() trả danh sách đã chốt
	services.NightClock.Reset(night)
	services.TaskService.BuildNight()
	services.ItemService.SpawnNight(night) -- sau BuildNight: đồ ưu tiên toà có task
	-- Gán role (C2) phải làm ở đây, trước ResetAll, để MaxSanity tính theo role. RoleService còn là stub
	services.SanityService.ResetAll()
	applyZoneBlocks()
	gatherAtGuardHouse()

	local delay = Config.Night.StartDelayByNight[night] or Config.Night.StartDelaySeconds
	if delay > 0 then
		-- HUD đếm ngược "Bắt đầu sau 3… 2… 1…" theo mốc này (giờ server)
		nightState:SetAttribute("StartAt", workspace:GetServerTimeNow() + delay)
		task.wait(delay)
		nightState:SetAttribute("StartAt", nil)
	end
	openGuardHouseDoors()
	if phase ~= "Night" then
		return -- đêm đã kết thúc trong lúc chờ (mọi người rời)
	end
	services.NightClock.Release(HOLD)
	spawnMonsters()
	services.IntruderAI.SpawnForNight(night)
end

-- Lệnh debug ------------------------------------------------------------------

local function printStatus()
	local parts = {}
	for _, p in (if phase == "Waiting" then Players:GetPlayers() else roster) do
		local where = if p.Parent == nil then "đã rời" elseif atGate(p) then "ở cổng" else ""
		table.insert(parts, `{p.Name} ({services.PlayerState.Get(p)}{if where ~= "" then ", " .. where else ""})`)
	end
	local gate = if phase == "Gate"
		then ` · cổng còn {math.max(0, math.ceil(gateEndsAt - workspace:GetServerTimeNow()))}s`
		else ""
	print(`[NightDirector] Đêm {night} · {phase}{gate} · chờ {expected} người · {table.concat(parts, ", ")}`)
end

local function nightCommand(_p: Player, action: string?, value: string?)
	if action == "start" then
		if phase ~= "Waiting" then
			error("Đêm đã bắt đầu")
		end
		forceStart = true
	elseif action == "dawn" then
		if phase ~= "Night" then
			error("Chỉ dùng được khi đang ở phase Night")
		end
		openGate()
	elseif action == "boss" then
		if phase ~= "Night" or not bossNight() then
			error("Chỉ dùng được ở phase Night của đêm có boss (Config.Night.BossByNight)")
		end
		startBoss(alivePlayers())
	elseif action == "run" then
		if phase ~= "Night" or not runHomeNight() then
			error("Chỉ dùng được ở phase Night của đêm chạy về nhà an toàn (Config.Night.RunHomeByNight)")
		end
		startRunHome()
	elseif action == "end" and (value == "win" or value == "lose") then
		endNight(value == "win", "Debug", if value == "win" then alivePlayers() else {})
	elseif action ~= nil then
		error("Dùng: /debug night [start | dawn | boss | run | end win|lose]")
	end
	printStatus()
end

-- API công khai (docs/contracts.md) -------------------------------------------

function NightDirector.Night(): number
	return night
end

-- Người của đêm còn trong trận. Lúc còn chờ thì là mọi người đang trong server
function NightDirector.Players(): { Player }
	if phase == "Waiting" then
		return Players:GetPlayers()
	end
	local list = {}
	for _, p in roster do
		if p.Parent ~= nil then
			table.insert(list, p)
		end
	end
	return list
end

function NightDirector.Phase(): Phase
	return phase
end

function NightDirector.Init(s: { [string]: any })
	services = s
	-- NightClock chạy ngay từ Start: giữ lại từ Init (mọi Init xong mới tới Start), đêm bắt đầu mới cho chạy
	s.NightClock.Hold(HOLD)
end

function NightDirector.Start()
	nightState = ReplicatedStorage:WaitForChild("NightState")
	nightState:SetAttribute("Phase", phase)
	services.DebugService.Register("night", nightCommand)
	services.DebugService.Register("start", function(p: Player)
		nightCommand(p, "start")
	end)

	services.NightClock.Dawn:Connect(openGate)
	services.BossService.Ended:Connect(function(won: boolean, _reason: string)
		if phase == "Boss" then
			-- Thắng: chỉ người đã qua cổng tính là sống sót (Tiến 30/12); lệnh debug thắng ngay thì chưa ai qua cổng
			local out = if won then services.BossService.Escaped() else {}
			endNight(won, if won then "BossWin" else "BossLost", if won and #out == 0 then alivePlayers() else out)
		end
	end)
	services.PlayerState.Changed:Connect(function(_p: Player, _old: string, new: string)
		if new == "Dead" then
			checkLose()
		end
	end)
	Players.PlayerRemoving:Connect(function()
		task.defer(checkLose) -- lúc này người rời vẫn còn Parent
	end)
	-- Place khoá một đêm (Workspace.DemCoDinh): biết đêm ngay từ đầu để bật đúng chỗ spawn trước khi ai vào
	local fixed = workspace:GetAttribute("DemCoDinh")
	if typeof(fixed) == "number" and Config.Task.MinByNight[fixed] then
		night = fixed
	end
	spawnForNight()
	Players.PlayerAdded:Connect(function(p: Player)
		readJoinData(p)
		spawnForNight() -- teleport data có thể đổi đêm: người vào sau chờ ở đúng chỗ spawn của đêm
	end)
	for _, p in Players:GetPlayers() do
		readJoinData(p)
	end
	spawnForNight()

	blockGuardHouseDoors()
	lockLobbyDoors()
	waitForPlayers()
	beginNight()

	while phase ~= "Ended" do
		if phase == "Gate" then
			checkGate(workspace:GetServerTimeNow() >= gateEndsAt)
		else
			stepLateSpawns()
			stepRunHome()
			stepBossAssembly()
		end
		task.wait(CHECK_SECONDS)
	end
end

return NightDirector
