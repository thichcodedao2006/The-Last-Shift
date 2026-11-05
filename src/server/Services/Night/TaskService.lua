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
--     Người mang vật rời trận hoặc chết thì task lùi về bước lấy vật đó.
--
-- Lệnh debug: /debug task                   → seed, task được bốc và tiến độ
--             /debug task step <TaskId|Nhom> → làm xong ngay bước đang mở của task
-- Muốn chạy lại đúng một ván: đặt Config.Dev.TaskSeed = seed in trong Output.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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
}

type TaskRun = {
	id: string, -- "N1-01"
	group: string, -- "KhoaVoi_37"
	template: string,
	def: TaskTemplate,
	building: string,
	steps: { StepRun },
	current: number, -- Chuỗi: bước đang mở
	done: boolean,
	workers: { [Player]: boolean }, -- ai đã làm ít nhất một node (helpers khi xong task)
}

type NodeRef = { run: TaskRun, step: number, done: boolean, seconds: number, noise: number? }

local TaskService = {}

TaskService.StepDone = Signal.new() :: Signal.Signal<string, number, Player> -- taskId, bước, người làm xong bước
TaskService.TaskDone = Signal.new() :: Signal.Signal<string, Player, { Player }> -- taskId, finisher, helpers

local Services: any
local nightState: Instance

local seed = 0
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

local function giveItem(p: Player, item: string, run: TaskRun)
	carrying[p] = carrying[p] or {}
	carrying[p][item] = run.id
	if isHeavy(run, item) then
		Services.MovementService.SetNoSprint(p, "Task:" .. item, true)
	end
end

local function takeItem(p: Player, item: string)
	local items = carrying[p]
	if items and items[item] then
		items[item] = nil
		Services.MovementService.SetNoSprint(p, "Task:" .. item, false)
	end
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
	Services.TelemetryService.Log("TaskDone", { task = run.id, group = run.group, finisher = finisher.UserId, helpers = #helpers })
	TaskService.TaskDone:Fire(run.id, finisher, helpers)
end

local function completeStep(run: TaskRun, index: number, p: Player)
	local step = run.steps[index]
	step.complete = true
	for _, node in step.nodes do
		closeNode(node)
	end
	if step.def.Type == "Pickup" and step.item then
		giveItem(p, step.item, run)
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
	run.workers[p] = true
	step.done += 1

	if step.def.Type == "Deliver" and step.item then
		takeItem(p, step.item)
	end
	if ref.noise then
		local pos = positionOf(node)
		if pos then
			Services.NoiseService.Emit(pos, ref.noise, "task", p)
		end
	end
	if step.done >= step.need then
		completeStep(run, ref.step, p)
	end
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
	for _, node in step.nodes do
		nodeRefs[node].done = false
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
end

local function dropItems(p: Player)
	local items = carrying[p]
	if items == nil then
		return
	end
	for item, taskId in items do
		local run = runById[taskId]
		takeItem(p, item)
		if run and not run.done then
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
	if count == 0 then
		count = Config.Dev.Players -- Studio: server chạy trước khi người chơi vào, chưa có teleport data
	end
	return math.clamp(count, 1, 4)
end

-- Số giây giữ E của một node: HoldGiay, NenGiay (canh nhịp), hoặc tạm cho mini game
local function secondsOf(node: Instance): number
	for _, name in { "HoldGiay", "NenGiay" } do
		local value = node:GetAttribute(name)
		if typeof(value) == "number" and value > 0 then
			return value
		end
	end
	local kind = node:GetAttribute("Kieu")
	if typeof(kind) == "string" and string.sub(kind, 1, 2) == "MG" then
		return Config.Task.MinigamePlaceholderSeconds
	end
	return Config.Task.DefaultHoldSeconds
end

local function noiseOf(node: Instance): number?
	local radius = node:GetAttribute("NoiseRadius")
	if typeof(radius) == "number" and radius > 0 then
		return radius
	end
	return if node:GetAttribute("On") == true then Config.Noise.TaskStep else nil
end

local function buildRun(pick: TaskPicker.Pick): TaskRun?
	local group = pick.group
	local def = Defs.Tasks[group.template] :: TaskTemplate
	local key = if group.key then "Chia:" .. group.key else nil
	local run: TaskRun = {
		id = pick.taskId,
		group = group.id,
		template = group.template,
		def = def,
		building = group.building,
		steps = {},
		current = 1,
		done = false,
		workers = {},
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
		})
	end
	for index, step in run.steps do
		for _, node in step.nodes do
			nodeRefs[node] = { run = run, step = index, done = false, seconds = secondsOf(node), noise = noiseOf(node) }
			node:SetAttribute("TaskId", run.id)
			node:SetAttribute("Active", true)
		end
	end
	return run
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
			table.insert(nodes, node)
		end
	end

	seed = Config.Dev.TaskSeed or (os.time() + math.random(0, 9999))
	local picks = TaskPicker.Pick(night, seed, nodes)
	local limit = Config.Dev.TaskCount
	for _, pick in picks do
		if limit and #runs >= limit then
			break
		end
		local run = buildRun(pick)
		if run then
			table.insert(runs, run)
			runById[run.id] = run
		end
	end

	tasksTotal = #runs
	local byNight = Config.Task.MinByNight[night]
	tasksMin = math.min(Config.Dev.TasksMinOverride or (byNight and byNight[k]) or tasksTotal, tasksTotal)
	tasksDone = 0
	writeProgress()

	for _, run in runs do
		openSteps(run)
	end

	local names = {}
	for _, run in runs do
		table.insert(names, `{run.id}={run.group}`)
	end
	print(`[TaskService] Đêm {night}, {k} người, seed {seed}: {tasksTotal} task, tối thiểu {tasksMin}: {table.concat(names, ", ")}`)
	Services.TelemetryService.Log("TaskPick", { night = night, seed = seed, players = k, tasks = table.concat(names, ",") })
end

-- Lệnh debug --------------------------------------------------------------------

local function printStatus()
	print(`[TaskService] seed {seed} · xong {tasksDone}/{tasksTotal}, tối thiểu {tasksMin}`)
	for _, run in runs do
		local parts = {}
		for index, step in run.steps do
			local mark = if step.complete then "x" elseif run.def.Kind == "Loose" or run.current == index then ">" else " "
			table.insert(parts, `[{mark}] {index}.{step.def.Type} {step.done}/{step.need}`)
		end
		print(`  {run.id} {run.group} ({run.def.Kind}){if run.done then " XONG" else ""}: {table.concat(parts, "  ")}`)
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

local function taskCommand(p: Player, action: string?, name: string?)
	if action == "step" and name then
		local run = findRun(name)
		if run == nil or run.done then
			error(`Không có task đang làm: {name}`)
		end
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
	printStatus()
end

-- API công khai (docs/contracts.md) ----------------------------------------------

function TaskService.Progress(): (number, number, number)
	return tasksDone, tasksMin, tasksTotal -- đã xong, tối thiểu, tổng
end

function TaskService.Init(services)
	Services = services
end

function TaskService.Start()
	nightState = ReplicatedStorage:WaitForChild("NightState")

	Services.InteractionService.Register(STEP_TAG, {
		HoldSeconds = function(_p: Player, node: Instance): number
			local ref = nodeRefs[node]
			return if ref then ref.seconds else 1
		end,
		Text = function(node: Instance): string
			local text = node:GetAttribute("ActionText")
			if typeof(text) == "string" and text ~= "" then
				return text
			end
			local ref = nodeRefs[node]
			return if ref then ref.run.steps[ref.step].def.Text else ""
		end,
		CanUse = canUse,
		OnComplete = function(p: Player, node: Instance)
			completeNode(p, node)
		end,
	})

	Players.PlayerRemoving:Connect(dropItems)
	Services.PlayerState.Changed:Connect(function(p: Player, _old: string, new: string)
		if new == "Dead" then
			dropItems(p)
		end
	end)

	Services.DebugService.Register("task", taskCommand)

	buildNight()
end

return TaskService
