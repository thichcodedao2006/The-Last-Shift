--!strict
-- Services/Night/TaskService (cụm K4 Luật của đêm) · C3.2, C3.3, random task (Kế hoạch random task 03/11)
-- Đầu đêm bốc task bằng TaskPicker theo seed, bật node được bốc, mở bước, đếm tiến độ,
-- ghi NightState.TasksDone/TasksMin/TasksTotal.
--
-- Cách chạy:
--   - TaskPicker bốc nhóm ứng viên (Nhom) theo quota; mỗi nhóm được bốc là một task của đêm, mã "N1-01"….
--     Node được bốc mang Attribute TaskId và Active = true (server ghi lúc chạy); nhóm không được bốc
--     thì vật chỉ là đồ trang trí.
--   - Bước đang mở thì node của nó mang tag TaskStep (code gắn); InteractionService đăng ký tag này,
--     nên chỉ node của bước đang mở mới hiện prompt giữ E. Xong node thì gỡ tag.
--   - Chuỗi (Chain): xong bước trước mới mở bước sau. Riêng lẻ (Loose): mở mọi bước cùng lúc,
--     nhiều người làm song song (InteractionService chỉ cho 1 người giữ E mỗi node).
--   - 4 loại bước (Defs.Tasks): Pickup (lấy vật hoặc chìa của nhóm), Deliver (giao vật đang mang;
--     NoSprint thì cấm chạy khi mang), Hold (giữ E một chỗ), Repeat (làm mọi node được bốc của bước).
--   - Số giây giữ E lấy từ node: HoldGiay, rồi NenGiay (canh nhịp); bước mini game chưa có thì tạm
--     Config.Task.MinigamePlaceholderSeconds. Bước ồn: node có NoiseRadius hoặc On = true.
--   - Vật của task (chìa, hồ sơ) do TaskService giữ, không chiếm 2 ô đồ của ItemService.
--     Bước lấy vật có nhiều node (rút 3 chìa xe, gom 2 hồ sơ): ai làm ít nhất 1 node của bước đều được cầm vật
--     khi bước xong, ai trong số đó cũng giao được. Giao xong thì mọi người cùng task bỏ vật đó.
--     Người cầm cuối cùng rời trận hoặc chết thì task lùi về bước lấy vật. Vật đang cầm ghi ở Player.TaskCarry.
--   - Trạng thái cho HUD: NightState.Tasks/<mã task> (Configuration) mang Title, Building, Main, Order, Kind,
--     Step, StepMax, Count, CountMax, Done, và mỗi bước i: S<i>Text, S<i>Building, S<i>Rooms, S<i>Count, S<i>Max,
--     S<i>Done (một trang sổ tay nhiệm vụ trên HUD). S<i>Rooms: các phòng của node được bốc (Attribute Phong).
--   - Bước mini game (Kieu MG…): khi Config.Task.Minigame.Enabled, InteractionService chờ client báo kết quả
--     thay vì đếm giờ; server từ chối kết quả đến sớm hơn Config.Task.Minigame.MinSeconds, huỷ khi quá
--     MaxSeconds hoặc khi quái vào trong MonsterRadius stud. Bước đã xong vẫn giữ.
--   - Canh nhịp (node có NenGiay): thả E giữa chừng thì tiến độ lưu ở Attribute TienDo (0–100) trên node,
--     lần sau chỉ phải giữ phần còn lại.
--   - Node được bốc mang Done (true khi làm xong, false khi task lùi bước) để Thế giới đóng/mở vật có MoDauDem.
--   - Đầu đêm bốc bằng TaskPicker.Choose: giới hạn quãng đường theo Config.Task.Route.
--
-- Lệnh debug: /debug task                      → seed, quãng đường, task được bốc và tiến độ
--             /debug task step <TaskId|Nhom>    → làm xong ngay bước đang mở của task
--             /debug task done <TaskId|Nhom>    → làm xong cả task
--             /debug task next                  → làm xong task tiếp theo trên bảng (Thành 17/12)
--             /debug task all                   → làm xong mọi task còn lại (Thành 17/12)
--             /debug task setdone <số>          → đặt số task đã xong (thử HUD, mốc qua đêm)
-- Muốn chạy lại đúng một ván: đặt Config.Dev.TaskSeed = seed in trong Output.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Defs = require(ReplicatedStorage.Shared.Defs)
local TaskDefs = require(ReplicatedStorage.Shared.Defs.TaskDefs)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local TaskPicker = require(script.Parent.TaskPicker)

type StepDef = TaskDefs.Step
type TaskTemplate = TaskDefs.TaskTemplate

local NODE_TAG = "TaskNode" -- Builder gắn (World Contract)
local STEP_TAG = "TaskStep" -- code gắn cho node của bước đang mở; Builder không gắn tay

type StepRun = {
	def: StepDef,
	nodes: { Instance },
	need: number, -- số node phải xong
	done: number,
	item: string?, -- vật bước này đưa (Pickup) hoặc cần mang (Deliver)
	needs: string?, -- chìa phải mang
	complete: boolean,
	holders: { [Player]: boolean }, -- Pickup: ai đã làm node của bước, cầm vật khi bước xong
}

type TaskRun = {
	id: string, -- "N1-01"
	group: string, -- "KhoaVoi_37"
	template: string,
	def: TaskTemplate,
	building: string,
	zone: number,
	steps: { StepRun },
	current: number, -- Chuỗi: bước đang mở
	done: boolean,
	workers: { [Player]: boolean }, -- ai đã làm ít nhất một node (helpers khi xong task)
	order: number,
	state: Configuration?, -- NightState.Tasks/<id> cho HUD
	waitFor: string?, -- khoá luồng: mã task phải xong trước (TaskDefs After); nil là đã mở
}

type NodeRef = { run: TaskRun, step: number, done: boolean, seconds: number, noise: number? }

local TaskService = {}

TaskService.StepDone = Signal.new() :: Signal.Signal<string, number, Player> -- taskId, bước, người làm xong bước
TaskService.TaskDone = Signal.new() :: Signal.Signal<string, Player, { Player }> -- taskId, finisher, helpers

local Services: any
local nightState: Instance
local tasksFolder: Folder? = nil

local seed = 0
local routeInfo = "" -- quãng đường của ván, in cùng seed
local rhythmStart: { [Instance]: { player: Player, at: number, full: number } } = {} -- canh nhịp đang giữ
local runs: { TaskRun } = {}
local runById: { [string]: TaskRun } = {}
local nodeRefs: { [Instance]: NodeRef } = {}
local carrying: { [Player]: { [string]: string } } = {} -- người → vật → taskId
local tasksDone, tasksMin, tasksTotal = 0, 0, 0

-- Vật và node ------------------------------------------------------------

local function positionOf(instance: Instance): Vector3?
	if instance:IsA("BasePart") then
		return instance.Position
	elseif instance:IsA("Model") then
		return instance:GetPivot().Position
	end
	return nil
end

local function hasItem(p: Player, item: string): boolean
	local items = carrying[p]
	return items ~= nil and items[item] ~= nil
end

-- Vật này có bước Deliver mang cờ NoSprint không
local function isHeavy(run: TaskRun, item: string): boolean
	for _, step in run.steps do
		if step.def.Type == "Deliver" and step.item == item and step.def.NoSprint then
			return true
		end
	end
	return false
end

-- Player.TaskCarry: các vật đang cầm, cách nhau dấu phẩy ("" nếu không cầm gì)
local function writeCarry(p: Player)
	local names = {}
	local items = carrying[p]
	if items then
		for item in items do
		table.insert(names, item)
		end
	end
	table.sort(names)
	p:SetAttribute("TaskCarry", table.concat(names, ","))
end

local function giveItem(p: Player, item: string, run: TaskRun)
	carrying[p] = carrying[p] or {}
	carrying[p][item] = run.id
	writeCarry(p)
	if isHeavy(run, item) then
		Services.MovementService.SetNoSprint(p, "Task:" .. item, true)
	end
end

local function takeItem(p: Player, item: string)
	local items = carrying[p]
	if items and items[item] then
		items[item] = nil
		Services.MovementService.SetNoSprint(p, "Task:" .. item, false)
		writeCarry(p)
	end
end

-- Bỏ vật `item` của task này khỏi tay mọi người
local function takeItemFromAll(run: TaskRun, item: string)
	for p, items in carrying do
		if items[item] == run.id then
			takeItem(p, item)
		end
	end
end

-- Còn ai khác (không phải `except`) đang cầm vật này của task không
local function someoneCarries(run: TaskRun, item: string, except: Player): boolean
	for p, items in carrying do
		if p ~= except and p.Parent ~= nil and items[item] == run.id then
			return true
		end
	end
	return false
end

local function openNode(node: Instance)
	CollectionService:AddTag(node, STEP_TAG) -- InteractionService thấy tag và tự gắn Interactable
end

local function closeNode(node: Instance)
	CollectionService:RemoveTag(node, STEP_TAG)
end

local function openStep(run: TaskRun, index: number)
	local step = run.steps[index]
	if step == nil or step.complete then
		return
	end
	for _, node in step.nodes do
		if not nodeRefs[node].done then
			openNode(node)
		end
	end
end

local function openSteps(run: TaskRun)
	if run.waitFor then
		return -- khoá luồng: task trước chưa xong
	end
	if run.def.Kind == "Chain" then
		openStep(run, run.current)
	else
		for index in run.steps do
			openStep(run, index)
		end
	end
end

local function closeAll(run: TaskRun)
	for _, step in run.steps do
		for _, node in step.nodes do
			closeNode(node)
		end
	end
end

local function writeProgress()
	nightState:SetAttribute("TasksDone", tasksDone)
	nightState:SetAttribute("TasksMin", tasksMin)
	nightState:SetAttribute("TasksTotal", tasksTotal)
end

-- Bước HUD hiện: Chuỗi là bước đang mở; Riêng lẻ là bước đầu tiên chưa xong
local function shownStep(run: TaskRun): number
	if run.done then
		return #run.steps
	end
	if run.def.Kind == "Chain" then
		return run.current
	end
	for index, step in run.steps do
		if not step.complete then
			return index
		end
	end
	return #run.steps
end

-- NightState.Tasks/<id>: dữ liệu một dòng trên bảng task của HUD
local function writeRun(run: TaskRun)
	local state = run.state
	if state == nil then
		return
	end
	local index = shownStep(run)
	local step = run.steps[index]
	state:SetAttribute("Step", index)
	state:SetAttribute("StepMax", #run.steps)
	state:SetAttribute("Count", if run.done then step.need else step.done)
	state:SetAttribute("CountMax", step.need)
	state:SetAttribute("Done", run.done)
	for i, stepRun in run.steps do
		state:SetAttribute(`S{i}Count`, if stepRun.complete then stepRun.need else stepRun.done)
		state:SetAttribute(`S{i}Done`, stepRun.complete)
	end
end

-- Chữ, toà và phòng của một bước cho sổ tay HUD. Chữ lấy ActionText của node riêng của nhóm (node bước chung
-- ở 41 dùng cho mọi nhóm nên chữ có thể ghi tên toà khác), không có thì chữ của bước trong TaskDefs.
-- Phòng: Attribute Phong của các node được bốc, bỏ trùng, giữ thứ tự node ("Phòng P1, Phòng P2")
local function stepLabel(run: TaskRun, step: StepRun): (string, string, string)
	local text: string? = nil
	local building = run.building
	local rooms: { string } = {}
	for _, node in step.nodes do
		local own = node:GetAttribute("Nhom") ~= "*"
		local action = node:GetAttribute("ActionText")
		if own and text == nil and not step.def.Lockpick and typeof(action) == "string" and action ~= "" then
			text = action
		end
		local code = node:GetAttribute("Building")
		if not own and typeof(code) == "string" then
			building = code -- bước chung: làm ở toà của node chung (41)
		end
		local room = node:GetAttribute("Phong")
		if typeof(room) == "string" and room ~= "" and not table.find(rooms, room) then
			table.insert(rooms, room)
		end
	end
	return text or step.def.Text, building, table.concat(rooms, ", ")
end

local function createState(run: TaskRun)
	if tasksFolder == nil then
		local folder = Instance.new("Folder")
		folder.Name = "Tasks"
		folder.Parent = nightState
		tasksFolder = folder
	end
	local template = (Defs.TaskTemplates :: any)[run.template]
	local state = Instance.new("Configuration")
	state.Name = run.id
	state:SetAttribute("Title", if template and template.Title then template.Title else run.def.Name)
	state:SetAttribute("Building", run.building)
	state:SetAttribute("Main", run.def.Side ~= true)
	state:SetAttribute("Order", run.order)
	state:SetAttribute("Kind", run.def.Kind)
	-- Khoá luồng: bảng giao ca hiện "LOCKED" và tên việc phải xong trước
	local before = if run.waitFor then runById[run.waitFor] else nil
	local beforeTemplate = if before then (Defs.TaskTemplates :: any)[before.template] else nil
	state:SetAttribute("Locked", run.waitFor ~= nil)
	state:SetAttribute("LockedBy", if beforeTemplate then beforeTemplate.Title elseif before then before.def.Name else nil)
	for i, step in run.steps do
		local text, building, rooms = stepLabel(run, step)
		state:SetAttribute(`S{i}Text`, text)
		state:SetAttribute(`S{i}Building`, building)
		state:SetAttribute(`S{i}Rooms`, rooms)
		state:SetAttribute(`S{i}Max`, step.need)
	end
	state.Parent = tasksFolder
	run.state = state
	writeRun(run)
end

-- Hoàn thành ---------------------------------------------------------------

local function finishTask(run: TaskRun, finisher: Player)
	run.done = true
	closeAll(run)
	-- Vật của task (chìa còn trong tay) hết dùng
	for p, items in carrying do
		for item, taskId in items do
			if taskId == run.id then
				takeItem(p, item)
			end
		end
	end
	local helpers = {}
	for p in run.workers do
		if p ~= finisher and p.Parent ~= nil then
			table.insert(helpers, p)
		end
	end
	tasksDone += 1
	writeProgress()
	writeRun(run)
	Services.TelemetryService.Log("TaskDone", { task = run.id, group = run.group, finisher = finisher.UserId, helpers = #helpers })
	-- Khoá luồng: mở task đang chờ task này (B chờ A, D chờ C)
	for _, other in runs do
		if other.waitFor == run.id then
			other.waitFor = nil
			if other.state then
				other.state:SetAttribute("Locked", false)
				other.state:SetAttribute("LockedBy", nil)
			end
			openSteps(other)
			print(`[TaskService] {other.id} ({other.group}) mở khoá vì {run.id} ({run.group}) đã xong`)
		end
	end
	TaskService.TaskDone:Fire(run.id, finisher, helpers)
end

local function completeStep(run: TaskRun, index: number, p: Player)
	local step = run.steps[index]
	step.complete = true
	for _, node in step.nodes do
		closeNode(node)
	end
	if step.def.Type == "Pickup" and step.item then
		for holder in step.holders do
			if holder.Parent ~= nil and holder ~= p then
				giveItem(holder, step.item, run)
			end
		end
		giveItem(p, step.item, run)
	elseif step.def.Type == "Deliver" and step.item then
		takeItemFromAll(run, step.item)
	end
	TaskService.StepDone:Fire(run.id, index, p)

	for _, other in run.steps do
		if not other.complete then
			if run.def.Kind == "Chain" then
				run.current = index + 1
				openStep(run, run.current)
			end
			return
		end
	end
	finishTask(run, p)
end

-- Điều kiện làm node: bước đang mở, có vật cần mang. Dùng cho CanUse và kiểm lại lúc xong
local function canUse(p: Player, node: Instance): boolean
	local ref = nodeRefs[node]
	if ref == nil or ref.done or ref.run.done then
		return false
	end
	local run = ref.run
	if run.waitFor then
		return false
	end
	local step = run.steps[ref.step]
	if step.complete or (run.def.Kind == "Chain" and run.current ~= ref.step) then
		return false
	end
	if step.def.Type == "Deliver" and step.item and not hasItem(p, step.item) then
		return false
	end
	if step.needs and not hasItem(p, step.needs) then
		return false
	end
	return true
end

local function completeNode(p: Player, node: Instance, force: boolean?)
	if not force and not canUse(p, node) then
		return -- trong lúc giữ E đã mất vật hoặc bước bị lùi
	end
	local ref = nodeRefs[node]
	local run = ref.run
	local step = run.steps[ref.step]
	ref.done = true
	closeNode(node)
	node:SetAttribute("Done", true)
	run.workers[p] = true
	step.done += 1
	if step.def.Type == "Pickup" then
		step.holders[p] = true
	end

	-- Deliver: vật chỉ bị lấy khi cả bước xong (completeStep), để bước nhiều node vẫn giao tiếp được
	if ref.noise then
		local pos = positionOf(node)
		if pos then
			Services.NoiseService.Emit(pos, ref.noise, "task", p)
		end
	end
	if step.done >= step.need then
		completeStep(run, ref.step, p)
	end
	writeRun(run)
end

-- Mất vật: người mang rời trận hoặc chết thì task lùi về bước lấy vật -----------

local function pickupStepOf(run: TaskRun, item: string): number?
	for index, step in run.steps do
		if step.def.Type == "Pickup" and step.item == item then
			return index
		end
	end
	return nil
end

local function resetStep(step: StepRun)
	step.done = 0
	step.complete = false
	step.holders = {}
	for _, node in step.nodes do
		nodeRefs[node].done = false
		node:SetAttribute("Done", false)
		node:SetAttribute("TienDo", nil)
		node:SetAttribute("TienDoPhan", nil)
	end
end

local function rewind(run: TaskRun, from: number)
	closeAll(run)
	local last = if run.def.Kind == "Chain" then #run.steps else from
	for index = from, last do
		resetStep(run.steps[index])
	end
	-- Vật lấy ở các bước bị lùi cũng mất, ai đang mang
	for p, items in carrying do
		for item, taskId in items do
			local at = if taskId == run.id then pickupStepOf(run, item) else nil
			if at and at >= from and at <= last then
				takeItem(p, item)
			end
		end
	end
	if run.def.Kind == "Chain" then
		run.current = from
	end
	openSteps(run)
	writeRun(run)
end

local function stepsOfAll(): { StepRun }
	local list = {}
	for _, run in runs do
		for _, step in run.steps do
			table.insert(list, step)
		end
	end
	return list
end

local function dropItems(p: Player)
	for _, step in stepsOfAll() do
		step.holders[p] = nil
	end
	local items = carrying[p]
	if items == nil then
		return
	end
	for item, taskId in items do
		local run = runById[taskId]
		takeItem(p, item)
		if run and not run.done and not someoneCarries(run, item, p) then
			local at = pickupStepOf(run, item)
			if at then
				rewind(run, at)
			end
		end
	end
	carrying[p] = nil
end

-- Tạo task của đêm -----------------------------------------------------------

local function playerCount(): number
	local count = #Services.NightDirector.Players()
	if count == 0 and RunService:IsStudio() then
		count = Config.Dev.Players -- Studio: server chạy trước khi người chơi vào, chưa có teleport data
	end
	return math.clamp(count, 1, #Config.Task.MinByNight[1])
end

-- Giá trị trên node thắng giá trị mặc định của bước trong TaskDefs (Hold, Minigame, Rhythm, Noise)
local function positiveAttribute(node: Instance, name: string): number?
	local value = node:GetAttribute(name)
	return if typeof(value) == "number" and value > 0 then value else nil
end

-- Loại mini game: Kieu trên node, không có thì Minigame của bước. Kieu khác MG… (Hold, CanhNhip) thì trả về nil
local function minigameKind(node: Instance, stepDef: StepDef): string?
	if stepDef.Lockpick and stepDef.Minigame then
		return stepDef.Minigame -- bẻ khoá: node cũ còn Kieu = Hold của bước "đóng và khoá cửa"
	end
	local kind = node:GetAttribute("Kieu")
	local value = if typeof(kind) == "string" then kind else stepDef.Minigame
	return if value and string.sub(value, 1, 2) == "MG" then value else nil
end

-- Số giây canh nhịp, nil nếu không phải bước canh nhịp
local function rhythmSeconds(node: Instance, stepDef: StepDef): number?
	if positiveAttribute(node, "HoldGiay") then
		return nil
	end
	return positiveAttribute(node, "NenGiay") or stepDef.Rhythm
end

-- Số giây giữ E của một node: HoldGiay, canh nhịp, Hold của bước, hoặc tạm cho mini game
local function secondsOf(node: Instance, stepDef: StepDef): number
	local value = positiveAttribute(node, "HoldGiay") or rhythmSeconds(node, stepDef)
	if value then
		return value
	end
	if minigameKind(node, stepDef) then
		return Config.Task.MinigamePlaceholderSeconds
	end
	return stepDef.Hold or Config.Task.DefaultHoldSeconds
end

local function stepDefOf(node: Instance): StepDef?
	local ref = nodeRefs[node]
	return if ref then ref.run.steps[ref.step].def else nil
end

-- Canh nhịp: tiến độ giữ được giữa các lần thả E
local function isRhythm(node: Instance): boolean
	local stepDef = stepDefOf(node)
	return stepDef ~= nil and rhythmSeconds(node, stepDef) ~= nil
end

local function rhythmProgress(node: Instance): number
	local value = node:GetAttribute("TienDo")
	return if typeof(value) == "number" then math.clamp(value, 0, 100) else 0
end

local function noiseOf(node: Instance, stepDef: StepDef): number?
	local radius = positiveAttribute(node, "NoiseRadius")
	if radius then
		return radius
	end
	return if node:GetAttribute("On") == true then Config.Noise.TaskStep else stepDef.Noise
end

local function buildRun(pick: TaskPicker.Pick, order: number): TaskRun?
	local group = pick.group
	local def = Defs.Tasks[group.template] :: TaskTemplate
	local key = if group.key then "Chia:" .. group.key else nil
	local run: TaskRun = {
		id = pick.taskId,
		group = group.id,
		template = group.template,
		def = def,
		building = group.building,
		zone = group.zone,
		steps = {},
		current = 1,
		done = false,
		workers = {},
		order = order,
		state = nil,
	}
	for index, stepDef in def.Steps do
		local nodes: { Instance } = {}
		for _, node in pick.active do
			if node:GetAttribute("Step") == index then
				table.insert(nodes, node)
			end
		end
		table.sort(nodes, function(a, b)
			return a.Name < b.Name
		end)
		if #nodes == 0 then
			warn(`[TaskService] Nhóm {group.id} thiếu node bước {index} của mẫu {group.template}, bỏ task`)
			return nil
		end
		local item = stepDef.Item
		if stepDef.TakesKey then
			item = key
		end
		if (stepDef.TakesKey or stepDef.NeedsKey) and key == nil then
			warn(`[TaskService] Nhóm {group.id} bước {index} cần chìa nhưng không node nào có KeyId; bỏ điều kiện chìa`)
		end
		table.insert(run.steps, {
			def = stepDef,
			nodes = nodes,
			need = #nodes,
			done = 0,
			item = item,
			needs = if stepDef.NeedsKey then key else nil,
			complete = false,
			holders = {},
		})
	end
	for index, step in run.steps do
		for _, node in step.nodes do
			nodeRefs[node] = {
				run = run,
				step = index,
				done = false,
				seconds = secondsOf(node, step.def),
				noise = noiseOf(node, step.def),
			}
			node:SetAttribute("TaskId", run.id)
			node:SetAttribute("Active", true)
			node:SetAttribute("Done", false)
		end
	end
	return run
end

-- Task tối thiểu theo số người (Config.Task.MinByNight), không quá số task bốc được
local function minFor(night: number, k: number): number
	local byNight = Config.Task.MinByNight[night]
	return math.min(Config.Dev.TasksMinOverride or (byNight and byNight[k]) or tasksTotal, tasksTotal)
end

-- Người vào hoặc rời trận: tính lại task tối thiểu. Thêm người không làm tăng mức khi đã có task xong,
-- để không ai bị kẹt mốc đã đạt
local function refreshMin()
	local newMin = minFor(Services.NightDirector.Night(), playerCount())
	if tasksDone > 0 and newMin > tasksMin then
		return
	end
	if newMin ~= tasksMin then
		tasksMin = newMin
		writeProgress()
	end
end

local function buildNight()
	local night = Services.NightDirector.Night()
	local k = playerCount()

	local nodes: { Instance } = {}
	for _, node in CollectionService:GetTagged(NODE_TAG) do
		if node:IsDescendantOf(workspace) then
			-- Xoá dấu của ván trước (TaskId, Active do server ghi lúc chạy)
			node:SetAttribute("TaskId", nil)
			node:SetAttribute("Active", nil)
			node:SetAttribute("Done", nil)
			node:SetAttribute("TienDo", nil)
			node:SetAttribute("TienDoPhan", nil)
			table.insert(nodes, node)
		end
	end

	-- Tổng số task theo số người đã chốt lúc bắt đầu đêm (GDD 3.2); đêm không có bảng thì đủ quota
	local countByNight = Config.Task.CountByNight[night]
	local count = if countByNight then countByNight[math.min(k, #countByNight)] else nil
	local choice = TaskPicker.Choose(night, Config.Dev.TaskSeed or (os.time() + math.random(0, 9999)), nodes, count)
	seed = choice.seed
	local picks = choice.picks
	routeInfo = if choice.route and choice.base
		then `, quãng đường {math.round(choice.route)}/{math.round(choice.base)} stud`
		else ""
	local limit = Config.Dev.TaskCount
	for index, pick in picks do
		if limit and #runs >= limit then
			break
		end
		local run = buildRun(pick, index)
		if run then
			table.insert(runs, run)
			runById[run.id] = run
		end
	end

	-- Khoá luồng (TaskDefs After): task chờ task của mẫu After trong cùng đêm; đêm không bốc mẫu đó thì mở luôn
	for _, run in runs do
		local after = run.def.After
		if after then
			for _, other in runs do
				if other ~= run and other.template == after then
					run.waitFor = other.id
				end
			end
		end
	end

	-- Bảng giao ca: việc mở ngay (A, C) xếp trước, việc nối tiếp (B, D) xếp sau, nên tờ trái là việc đầu chuỗi,
	-- tờ "(TIẾP)" là việc làm tiếp. Mỗi nhóm giữ thứ tự bốc.
	local ordered: { TaskRun } = {}
	for _, run in runs do
		if run.waitFor == nil then
			table.insert(ordered, run)
		end
	end
	for _, run in runs do
		if run.waitFor ~= nil then
			table.insert(ordered, run)
		end
	end
	for i, run in ordered do
		run.order = i
	end
	runs = ordered

	tasksTotal = #runs
	tasksMin = minFor(night, k)
	tasksDone = 0
	writeProgress()

	for _, run in runs do
		createState(run)
		openSteps(run)
	end

	local names = {}
	for _, run in runs do
		table.insert(names, `{run.id}={run.group}`)
	end
	print(`[TaskService] Đêm {night}, {k} người, seed {seed}{routeInfo}: {tasksTotal} task, tối thiểu {tasksMin}: {table.concat(names, ", ")}`)
	Services.TelemetryService.Log("TaskPick", {
		night = night,
		seed = seed,
		players = k,
		route = choice.route,
		tasks = table.concat(names, ","),
	})
end

-- Lệnh debug --------------------------------------------------------------------

local function printStatus()
	print(`[TaskService] seed {seed}{routeInfo} · xong {tasksDone}/{tasksTotal}, tối thiểu {tasksMin}`)
	for _, run in runs do
		local parts = {}
		for index, step in run.steps do
			local mark = if step.complete then "x" elseif run.def.Kind == "Loose" or run.current == index then ">" else " "
			table.insert(parts, `[{mark}] {index}.{step.def.Type} {step.done}/{step.need}`)
		end
		local lock = if run.waitFor then ` KHOÁ (chờ {run.waitFor})` else ""
		print(`  {run.id} {run.group} ({run.def.Kind}){if run.done then " XONG" else ""}{lock}: {table.concat(parts, "  ")}`)
	end
	for p, items in carrying do
		for item, taskId in items do
			print(`  {p.Name} đang mang {item} ({taskId})`)
		end
	end
end

local function findRun(name: string): TaskRun?
	if runById[name] then
		return runById[name]
	end
	for _, run in runs do
		if run.group == name then
			return run
		end
	end
	return nil
end

-- Làm xong ngay bước đang mở (Riêng lẻ: bước đầu tiên chưa xong); người gõ lệnh được tính là người làm
local function forceStep(p: Player, run: TaskRun)
	local index: number? = if run.def.Kind == "Chain" then run.current else nil
	if index == nil then
		for i, step in run.steps do
			if not step.complete then
				index = i
				break
			end
		end
	end
	local step = run.steps[index :: number]
	for _, node in step.nodes do
		if not step.complete and not nodeRefs[node].done then
			if step.def.Type == "Deliver" and step.item and not hasItem(p, step.item) then
				giveItem(p, step.item, run)
			end
			completeNode(p, node, true)
		end
	end
end

-- Làm xong cả task (mọi bước còn lại)
local function finishRun(p: Player, run: TaskRun)
	for _ = 1, #run.steps do
		if run.done then
			break
		end
		forceStep(p, run)
	end
end

-- Task chưa xong, không khoá, theo thứ tự trên bảng
local function nextOpenRun(): TaskRun?
	for _, run in runs do
		if not run.done and run.waitFor == nil then
			return run
		end
	end
	return nil
end

local function taskCommand(p: Player, action: string?, value: string?)
	if action == "all" or action == "next" then
		-- (Thành 17/12) all: làm xong mọi task còn lại (task khoá chờ task trước thì làm sau khi mở); next: xong 1 task
		local count = 0
		for _ = 1, #runs * 2 do
			local run = nextOpenRun()
			if run == nil then
				break
			end
			finishRun(p, run)
			count += 1
			if action == "next" then
				break
			end
		end
		if count == 0 then
			error("Không còn task nào làm được (đã xong hết hoặc chưa bốc task: /debug night start trước)")
		end
		print(`[TaskService] Debug: làm xong {count} task`)
	elseif (action == "step" or action == "done") and value then
		local run = findRun(value)
		if run == nil or run.done then
			error(`Không có task đang làm: {value}`)
		end
		if run.waitFor then
			error(`{run.id} đang khoá, chờ {run.waitFor} xong`)
		end
		if action == "step" then
			forceStep(p, run)
		else
			finishRun(p, run)
		end
	elseif action == "setdone" and value then
		local count = tonumber(value)
		if count == nil then
			error("Cần một số: /debug task setdone <số>")
		end
		tasksDone = math.clamp(math.floor(count), 0, tasksTotal)
		writeProgress()
	elseif action ~= nil then
		error("Dùng: /debug task [all | next | step|done <TaskId|Nhom> | setdone <số>]")
	end
	printStatus()
end

-- Mini game: node có Kieu MG… thì InteractionService chờ client báo kết quả, sớm nhất sau MinSeconds giây
local function minigameOf(_p: Player?, node: Instance): (string?, number?, number?)
	local settings = Config.Task.Minigame
	if not settings.Enabled then
		return nil, nil, nil
	end
	local stepDef = stepDefOf(node)
	local kind = if stepDef then minigameKind(node, stepDef) else nil
	if kind == nil then
		return nil, nil, nil
	end
	local seconds = settings.MinSeconds[kind]
	if seconds == nil then
		return nil, nil, nil -- Hold, CanhNhip và mini game chưa khai báo: giữ E như thường
	end
	return kind, seconds, settings.MaxSeconds
end

-- Mini game đang chơi mà quái vào gần thì đóng; giữ E thường thì không
local function shouldStop(p: Player, _node: Instance, minigame: string?): string?
	if minigame == nil then
		return nil
	end
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return nil
	end
	local radius = Config.Task.Minigame.MonsterRadius
	for _, monster in Services.MonsterAI.All() do
		if monster:IsDescendantOf(workspace) and (monster:GetPivot().Position - root.Position).Magnitude <= radius then
			return "monster"
		end
	end
	return nil
end

-- Canh nhịp: thả E giữa chừng thì cộng phần đã giữ vào TienDo
local function onCancel(p: Player, node: Instance, reason: string)
	local started = rhythmStart[node]
	if started == nil or started.player ~= p then
		return
	end
	rhythmStart[node] = nil
	if reason == "gone" then
		return -- node bị đóng vì task lùi bước: TienDo đã được xoá, không ghi lại
	end
	local ref = nodeRefs[node]
	if ref == nil or ref.done then
		return
	end
	local held = workspace:GetServerTimeNow() - started.at
	local gained = held / started.full * 100
	-- Không cho tròn 100 khi chưa xong: phải giữ nốt để server gọi OnComplete
	node:SetAttribute("TienDo", math.min(rhythmProgress(node) + gained, 99))
end

-- API công khai (docs/contracts.md) ----------------------------------------------

-- Mini game báo xong một phần (MG4: treo xong chìa thứ n): ghi TienDoPhan theo thứ tự báo, để tủ chìa hiện chìa
local function onProgress(p: Player, node: Instance, part: number)
	if part ~= math.floor(part) or part < 1 or part > Config.Task.MinigameMaxParts or not canUse(p, node) then
		return
	end
	local current = node:GetAttribute("TienDoPhan")
	local list = if typeof(current) == "string" and current ~= "" then string.split(current, ",") else {}
	if table.find(list, tostring(part)) then
		return
	end
	table.insert(list, tostring(part))
	node:SetAttribute("TienDoPhan", table.concat(list, ","))
end

function TaskService.Progress(): (number, number, number)
	return tasksDone, tasksMin, tasksTotal -- đã xong, tối thiểu, tổng
end

export type ActiveTask = { taskId: string, building: string, zone: number, done: boolean }

-- Task của ván: toà và khu, để ItemSpawn ưu tiên toà có task và quái tuần tra khu nhiều task
function TaskService.Active(): { ActiveTask }
	local list: { ActiveTask } = {}
	for _, run in runs do
		table.insert(list, { taskId = run.id, building = run.building, zone = run.zone, done = run.done })
	end
	return list
end


-- Chìa vạn năng (ItemService): xong luôn bước "lấy chìa" (TakesKey) đang mở của task có cửa cần chìa
-- gần `pos` nhất (node của bước NeedsKey trong `range` stud). Người dùng nhận chìa như khi tự lấy.
-- Trả true nếu đã bỏ qua được một bước.
function TaskService.SkipKeyStep(p: Player, pos: Vector3, range: number): boolean
	local bestRun: TaskRun? = nil
	local bestIndex = 0
	local bestDistance = range
	for _, run in runs do
		if run.done then
			continue
		end
		for index, step in run.steps do
			if step.complete or not step.def.TakesKey or (run.def.Kind == "Chain" and run.current ~= index) then
				continue
			end
			for _, other in run.steps do
				if other.needs ~= nil and other.needs == step.item then
					for _, node in other.nodes do
						local at = positionOf(node)
						local distance = if at then (at - pos).Magnitude else math.huge
						if distance <= bestDistance then
							bestRun, bestIndex, bestDistance = run, index, distance
						end
					end
				end
			end
		end
	end
	if bestRun == nil then
		return false
	end
	for _, node in bestRun.steps[bestIndex].nodes do
		if not nodeRefs[node].done then
			completeNode(p, node, true)
		end
	end
	print(`[TaskService] {p.Name} dùng chìa vạn năng: bỏ qua bước {bestIndex} của {bestRun.id}`)
	return true
end

-- NightDirector gọi khi đủ người: bốc task của đêm. Gọi lần hai thì bỏ qua
local built = false
function TaskService.BuildNight()
	if built then
		warn("[TaskService] BuildNight đã chạy, bỏ qua")
		return
	end
	built = true
	buildNight()
end

-- 6h: hủy task dở (GDD 2.2). Đóng mọi node của task chưa xong, bỏ vật đang mang; task đã xong giữ nguyên.
-- Xóa nodeRefs của task dở nên ai đang giữ E dở dang cũng không hoàn thành được nữa (canUse trả false)
function TaskService.CancelUnfinished()
	local cancelled = 0
	for _, run in runs do
		if not run.done then
			closeAll(run)
			for _, step in run.steps do
				for _, node in step.nodes do
					nodeRefs[node] = nil
				end
			end
			cancelled += 1
		end
	end
	for p, items in carrying do
		for item in items do
			takeItem(p, item)
		end
	end
	table.clear(rhythmStart)
	print(`[TaskService] 6h: hủy {cancelled} task dở`)
end


function TaskService.Init(services)
	Services = services
end

function TaskService.Start()
	nightState = ReplicatedStorage:WaitForChild("NightState")

	Services.InteractionService.Register(STEP_TAG, {
		HoldSeconds = function(p: Player, node: Instance): number
			local ref = nodeRefs[node]
			if ref == nil then
				return Config.Task.DefaultHoldSeconds
			end
			if isRhythm(node) then
				-- Thời gian thật = số giây gốc × hệ số role (InteractionService nhân); TienDo tính trên thời gian thật
				local remaining = ref.seconds * (1 - rhythmProgress(node) / 100)
				rhythmStart[node] = {
					player = p,
					at = workspace:GetServerTimeNow(),
					full = ref.seconds * Services.RoleService.Stat(p, "TaskHoldTime"),
				}
				return remaining
			end
			return ref.seconds
		end,
		Text = function(node: Instance): string
			local ref = nodeRefs[node]
			if ref and ref.run.steps[ref.step].def.Lockpick then
				return ref.run.steps[ref.step].def.Text -- ActionText cũ trên node là "Đóng và khoá cửa"
			end
			local text = node:GetAttribute("ActionText")
			if typeof(text) == "string" and text ~= "" then
				return text
			end
			return if ref then ref.run.steps[ref.step].def.Text else ""
		end,
		CanUse = canUse,
		Minigame = minigameOf,
		Tap = function(node: Instance): boolean
			return (minigameOf(nil, node)) ~= nil
		end,
		ShouldStop = shouldStop,
		OnCancel = onCancel,
		OnComplete = function(p: Player, node: Instance)
			rhythmStart[node] = nil
			completeNode(p, node)
			local ref = nodeRefs[node]
			if isRhythm(node) and ref and ref.done then
				node:SetAttribute("TienDo", 100) -- completeNode có thể từ chối (mất chìa giữa chừng): khi đó giữ TienDo cũ
			end
		end,
		OnProgress = onProgress
	})

	Players.PlayerRemoving:Connect(function(p: Player)
		dropItems(p)
		carrying[p] = nil
		task.defer(refreshMin) -- lúc này người rời vẫn còn trong danh sách Players
	end)
	Players.PlayerAdded:Connect(function(p: Player)
		p:SetAttribute("TaskCarry", "")
		refreshMin()
	end)
	for _, p in Players:GetPlayers() do
		p:SetAttribute("TaskCarry", "")
	end
	Services.PlayerState.Changed:Connect(function(p: Player, _old: string, new: string)
		if new == "Dead" then
			dropItems(p)
		end
	end)

	Services.DebugService.Register("task", taskCommand)

	--buildNight()
end

return TaskService
