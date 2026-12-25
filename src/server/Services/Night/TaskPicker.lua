--!strict
-- Services/Night/TaskPicker (cụm K4) · bộ chọn task đầu đêm (Kế hoạch random task, mục "Code server")
-- Module thuần, không có Init/Start: TaskService gọi TaskPicker.Pick(night, seed, nodes).
-- Không ghi gì lên map; trả về nhóm được bốc và node được bật. Cùng seed, cùng map thì ra cùng ván.
--
-- Luật (theo thứ tự):
--   1. Lọc nhóm có Dem chứa đêm này và toà đang mở (TaskPicker.BuildingOpen).
--   2. Mỗi mẫu tối đa 1 lần; mỗi toà tối đa 1 task, riêng 01 và 12 được 2.
--   3. Mỗi khu tối đa 1 nhóm có bước ồn (On) và 1 task chuỗi có chìa (KeyId).
--   4. Luật riêng của đêm (Config.Task.RulesByNight): nhóm cố định luôn được bốc, chỉ bốc trong các khu
--      được phép và trong danh sách nhóm của đêm (Groups), có cho lặp mẫu hay không.
--   5. Bốc theo quota khu × chính/phụ (Config.Task.QuotaByNight); thiếu thì lấy bù khu khác,
--      rồi mới cho lặp mẫu (trừ mẫu có bước chung ở 41, và trừ đêm có AllowRepeat = false).
--   6. Trong nhóm được bốc, bước có ChonNgauNhien = k thì chỉ bật k vật.
--   6b. Có count (Config.Task.CountByNight theo số người): bỏ ngẫu nhiên nhóm không cố định cho tới count.
--   7. Ngân sách quãng đường (TaskPicker.Choose, Config.Task.Route): tổng đường từ 41 qua các nhóm được bốc
--      rồi về 41 lệch quá Tolerance so với bộ gốc thì bốc lại với seed kế tiếp.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Defs = require(ReplicatedStorage.Shared.Defs)

export type Group = {
	id: string,             -- Nhom, ví dụ "KhoaVoi_37"
	template: string,       -- MauTask
	building: string,
	zone: number,
	nodes: { Instance },    -- node riêng của nhóm (chưa gồm bước chung)
	noisy: boolean,
	key: string?,           -- KeyId cửa của nhóm
}

export type Pick = {
	group: Group,
	taskId: string,               -- "N1-01"…
	active: { Instance },         -- node được bật, gồm cả bước chung ở 41
}

-- Luật riêng của một đêm (Config.Task.RulesByNight); đêm không có luật thì dùng bảng rỗng
type NightRules = { Fixed: { string }?, Zones: { number }?, AllowRepeat: boolean?, Groups: { string }? }
local NO_RULES: NightRules = {}

local TaskPicker = {}

-- Toà có mở trong đêm này không. Chưa có luật khoá toà theo đêm (khối Tây 01 dùng Dem = 3 trên node)
function TaskPicker.BuildingOpen(_building: string, _night: number): boolean
	return true
end

local function hasNight(node: Instance, night: number): boolean
	for x in tostring(node:GetAttribute("Dem") or ""):gmatch("%d+") do
		if tonumber(x) == night then
			return true
		end
	end
	return false
end

local function shuffle<T>(list: { T }, rng: Random)
	for i = #list, 2, -1 do
		local j = rng:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

local function positionOf(instance: Instance): Vector3?
	if instance:IsA("BasePart") then
		return instance.Position
	elseif instance:IsA("Model") then
		return instance:GetPivot().Position
	elseif instance:IsA("Attachment") then
		return instance.WorldPosition
	end
	return nil
end

-- Tâm của một danh sách node; nil nếu không node nào có vị trí
local function centerOf(nodes: { Instance }): Vector3?
	local sum, count = Vector3.zero, 0
	for _, node in nodes do
		local pos = positionOf(node)
		if pos then
			sum += pos
			count += 1
		end
	end
	return if count > 0 then sum / count else nil
end

local function byName(a: Instance, b: Instance): boolean
	return a.Name < b.Name
end

local function isSide(template: string): boolean
	local def = Defs.Tasks[template]
	return def ~= nil and def.Side == true
end

local function isKeyedChain(group: Group): boolean
	local def = Defs.Tasks[group.template]
	return def ~= nil and def.Kind == "Chain" and group.key ~= nil
end

-- Gom node thành nhóm ứng viên của đêm và bước chung theo mẫu
local function collect(nodes: { Instance }, night: number): ({ Group }, { [string]: { Instance } })
	local groups: { [string]: Group } = {}
	local shared: { [string]: { Instance } } = {}
	for _, node in nodes do
		local id, template = node:GetAttribute("Nhom"), node:GetAttribute("MauTask")
		if typeof(id) ~= "string" or typeof(template) ~= "string" or Defs.Tasks[template] == nil then
			continue
		end
		if id == "*" then
			shared[template] = shared[template] or {}
			table.insert(shared[template], node)
		elseif hasNight(node, night) then
			local group = groups[id]
			if group == nil then
				local zone = node:GetAttribute("Zone")
				group = {
					id = id,
					template = template,
					building = tostring(node:GetAttribute("Building") or "?"),
					zone = if typeof(zone) == "number" then zone else 0,
					nodes = {},
					noisy = false,
					key = nil,
				}
				groups[id] = group
			end
			table.insert(group.nodes, node)
			local step = node:GetAttribute("Step")
			local stepDef = if typeof(step) == "number" then Defs.Tasks[template].Steps[step] else nil
			if node:GetAttribute("On") == true or (stepDef ~= nil and stepDef.Noise ~= nil) then
				group.noisy = true
			end
			local key = node:GetAttribute("KeyId")
			if typeof(key) == "string" then
				group.key = key
			end
		end
	end
	local list: { Group } = {}
	for _, group in groups do
		if TaskPicker.BuildingOpen(group.building, night) then
			table.insert(list, group)
		end
	end
	-- GetTagged không giữ thứ tự: xếp cố định trước khi xáo để cùng seed ra cùng ván
	table.sort(list, function(a, b)
		return a.id < b.id
	end)
	return list, shared
end

-- Bật node: bước có ChonNgauNhien = k thì bốc k vật
local function activeNodes(group: Group, shared: { Instance }?, rng: Random): { Instance }
	local byStep: { [number]: { Instance } } = {}
	local steps: { number } = {}
	local all = table.clone(group.nodes)
	local sharedNodes: { Instance } = shared or {}
	for _, node in sharedNodes do
		table.insert(all, node)
	end
	for _, node in all do
		local step = node:GetAttribute("Step")
		if typeof(step) == "number" then
			if byStep[step] == nil then
				byStep[step] = {}
				table.insert(steps, step)
			end
			table.insert(byStep[step], node)
		end
	end
	table.sort(steps)
	local active: { Instance } = {}
	for _, step in steps do
		local list = byStep[step]
		table.sort(list, byName)
		shuffle(list, rng)
		local k = list[1]:GetAttribute("ChonNgauNhien")
		local count = if typeof(k) == "number" then math.clamp(k, 1, #list) else #list
		for i = 1, count do
			table.insert(active, list[i])
		end
	end
	return active
end

function TaskPicker.Pick(night: number, seed: number, nodes: { Instance }, count: number?): { Pick }
	local rng = Random.new(seed)
	local rules: NightRules = Config.Task.RulesByNight[night] or NO_RULES
	local list, shared = collect(nodes, night)
	local zones = rules.Zones
	local allowedGroups = rules.Groups
	if zones or allowedGroups then
		list = table.clone(list)
		for i = #list, 1, -1 do
			local group = list[i]
			if (zones and not table.find(zones, group.zone)) or (allowedGroups and not table.find(allowedGroups, group.id)) then
				table.remove(list, i)
			end
		end
	end
	shuffle(list, rng)

	local quota = Config.Task.QuotaByNight[night] or {}
	local left: { { number } } = {}
	for zone = 1, 3 do
		local q = quota[zone] or { 0, 0 }
		left[zone] = { q[1], q[2] }
	end

	local chosen: { Group } = {}
	local taken: { [string]: boolean } = {}
	local usedTemplate: { [string]: boolean } = {}
	local perBuilding: { [string]: number } = {}
	local noisyZone: { [number]: boolean } = {}
	local keyedZone: { [number]: boolean } = {}

	-- zone: khu có suất bị trừ (lấy bù khu khác thì trừ suất của khu đang thiếu)
	local function take(group: Group, zone: number)
		table.insert(chosen, group)
		taken[group.id] = true
		usedTemplate[group.template] = true
		perBuilding[group.building] = (perBuilding[group.building] or 0) + 1
		if group.noisy then
			noisyZone[group.zone] = true
		end
		if isKeyedChain(group) then
			keyedZone[group.zone] = true
		end
		local kind = if isSide(group.template) then 2 else 1
		local slot = left[zone]
		if slot then
			slot[kind] -= 1
		end
	end

	-- level 1: đúng khu, không lặp mẫu · 2: khu khác · 3: cho lặp mẫu (trừ mẫu có bước chung ở 41)
	local function allowed(group: Group, zone: number, kind: number, level: number): boolean
		local cap = Config.Task.TasksPerBuilding[group.building] or 1
		return not taken[group.id]
			and (level >= 2 or group.zone == zone)
			and (if isSide(group.template) then 2 else 1) == kind
			and (not usedTemplate[group.template] or (level >= 3 and shared[group.template] == nil))
			and (perBuilding[group.building] or 0) < cap
			and not (group.noisy and noisyZone[group.zone])
			and not (isKeyedChain(group) and keyedZone[group.zone])
	end

	-- Nhóm cố định: bốc trước, theo thứ tự trong Config
	local fixed: { string } = rules.Fixed or {}
	for _, id in fixed do
		local found = false
		for _, group in list do
			if group.id == id then
				found = true
				if not taken[group.id] then
					take(group, group.zone)
				end
				break
			end
		end
		if not found then
			warn(`[TaskPicker] Đêm {night}: không có nhóm cố định {id} (thiếu node, sai Dem hoặc ngoài khu được phép)`)
		end
	end

	local maxLevel = if rules.AllowRepeat == false then 2 else 3
	for level = 1, maxLevel do
		for zone = 1, 3 do
			for kind = 1, 2 do
				for _, group in list do
					if left[zone][kind] <= 0 then
						break
					end
					if allowed(group, zone, kind, level) then
						take(group, zone)
					end
				end
			end
		end
	end
	for zone = 1, 3 do
		if left[zone][1] > 0 or left[zone][2] > 0 then
			warn(`[TaskPicker] Đêm {night} thiếu task ở khu {zone} (chính {left[zone][1]}, phụ {left[zone][2]})`)
		end
	end

	-- Ít người: bỏ ngẫu nhiên nhóm không cố định cho tới đủ count (giữ thứ tự các nhóm còn lại)
	if count and #chosen > count then
		local droppable: { number } = {}
		for i, group in chosen do
			if not table.find(fixed, group.id) then
				table.insert(droppable, i)
			end
		end
		local drop: { [number]: boolean } = {}
		local toDrop = math.min(#chosen - count, #droppable)
		for _ = 1, toDrop do
			local j = rng:NextInteger(1, #droppable)
			drop[droppable[j]] = true
			table.remove(droppable, j)
		end
		local kept: { Group } = {}
		for i, group in chosen do
			if not drop[i] then
				table.insert(kept, group)
			end
		end
		chosen = kept
	end

	local picks: { Pick } = {}
	for i, group in chosen do
		table.insert(picks, {
			group = group,
			taskId = string.format("N%d-%02d", night, i),
			active = activeNodes(group, shared[group.template], rng),
		})
	end
	return picks
end

-- Đường đi từ hub (nhà bảo vệ 41) qua tâm các nhóm theo kiểu "đi tới chỗ gần nhất", rồi về hub.
-- Đường thẳng trên bản đồ, chưa tính đường vòng: chỉ dùng để so các seed với nhau.
local function routeLength(hub: Vector3, groups: { Group }): number
	local left: { Vector3 } = {}
	for _, group in groups do
		local center = centerOf(group.nodes)
		if center then
			table.insert(left, center)
		end
	end
	local total: number = 0
	local at: Vector3 = hub
	while #left > 0 do
		local best: number = 1
		for i, pos in left do
			if (pos - at).Magnitude < (left[best] - at).Magnitude then
				best = i
			end
		end
		local nextPos: Vector3 = left[best]
		table.remove(left, best)
		total += (nextPos - at).Magnitude
		at = nextPos
	end
	return total + (hub - at).Magnitude
end

export type Choice = {
	picks: { Pick },
	seed: number, -- seed thật đã dùng (seed gốc + số lần bốc lại)
	route: number?, -- quãng đường của ván, nil nếu đêm này không giới hạn
	base: number?, -- quãng đường của bộ gốc
}

-- Bốc task có giới hạn quãng đường (Config.Task.Route.ByNight[đêm]). Seed ngoài khoảng thì thử seed + 1…,
-- tối đa Config.Task.Route.MaxTries lần; không seed nào đạt thì lấy seed gần bộ gốc nhất.
-- count: tổng số task cần bốc (Config.Task.CountByNight theo số người); nil thì đủ quota.
function TaskPicker.Choose(night: number, seed: number, nodes: { Instance }, count: number?): Choice
	local budget = Config.Task.Route.ByNight[night]
	if budget == nil then
		return { picks = TaskPicker.Pick(night, seed, nodes, count), seed = seed, route = nil, base = nil }
	end
	local hubNodes: { Instance } = {}
	for _, node in nodes do
		if node:GetAttribute("Nhom") == "*" then
			table.insert(hubNodes, node)
		end
	end
	local hub = centerOf(hubNodes)
	if hub == nil then
		warn(`[TaskPicker] Đêm {night}: không có node bước chung (Nhom = "*") để làm mốc 41, bỏ qua giới hạn quãng đường`)
		return { picks = TaskPicker.Pick(night, seed, nodes, count), seed = seed, route = nil, base = nil }
	end
	local baseNames: { string } = budget.Base
	local tolerance: number = budget.Tolerance

	local list = collect(nodes, night)
	local baseGroups: { Group } = {}
	for _, group in list do
		if table.find(baseNames, group.id) then
			table.insert(baseGroups, group)
		end
	end
	if #baseGroups < #baseNames then
		local missing = #baseNames - #baseGroups
		warn(`[TaskPicker] Đêm {night}: bộ gốc thiếu {missing} nhóm trên map, quãng đường gốc tính trên phần còn lại`)
	end
	local base = routeLength(hub, baseGroups)
	-- Số task khác bộ gốc (ít hay nhiều người): đường qua các nhóm cố định lần nào cũng phải đi, chỉ phần còn lại co giãn
	-- theo số task (Tiến 25/12; co giãn cả quãng đường thì chơi một mình hay bốn người không seed nào đạt)
	if count and count ~= #baseGroups then
		local rules = Config.Task.RulesByNight[night]
		local fixed: { string } = rules and rules.Fixed or {}
		local fixedGroups: { Group } = {}
		for _, group in baseGroups do
			if table.find(fixed, group.id) then
				table.insert(fixedGroups, group)
			end
		end
		if #baseGroups > #fixedGroups then
			local fixedRoute = routeLength(hub, fixedGroups)
			base = fixedRoute + (base - fixedRoute) * (count - #fixedGroups) / (#baseGroups - #fixedGroups)
		end
	end

	local maxTries: number = Config.Task.Route.MaxTries
	local best: Choice? = nil
	local bestGap = math.huge
	for try = 0, maxTries - 1 do
		local s = seed + try
		local picks = TaskPicker.Pick(night, s, nodes, count)
		local groups: { Group } = {}
		for _, pick in picks do
			table.insert(groups, pick.group)
		end
		local route = routeLength(hub, groups)
		local choice: Choice = { picks = picks, seed = s, route = route, base = base }
		local gap = math.abs(route - base)
		if gap <= base * tolerance then
			return choice
		end
		if gap < bestGap then
			best, bestGap = choice, gap
		end
	end
	if best == nil then
		-- MaxTries < 1: không thử lần nào, bốc một lần như bình thường
		return { picks = TaskPicker.Pick(night, seed, nodes, count), seed = seed, route = nil, base = base }
	end
	local percent = tolerance * 100
	warn(`[TaskPicker] Đêm {night}: {maxTries} seed đều lệch quá {percent}% quãng đường gốc, lấy seed {best.seed}`)
	return best
end

return TaskPicker
