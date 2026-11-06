--!strict
-- Services/Night/TaskPicker (cụm K4) · bộ chọn task đầu đêm (Kế hoạch random task, mục "Code server")
-- Module thuần, không có Init/Start: TaskService gọi TaskPicker.Pick(night, seed, nodes).
-- Không ghi gì lên map; trả về nhóm được bốc và node được bật. Cùng seed, cùng map thì ra cùng ván.
--
-- Luật (theo thứ tự):
--   1. Lọc nhóm có Dem chứa đêm này và toà đang mở (TaskPicker.BuildingOpen).
--   2. Mỗi mẫu tối đa 1 lần; mỗi toà tối đa 1 task, riêng 01 và 12 được 2.
--   3. Mỗi khu tối đa 1 nhóm có bước ồn (On) và 1 task chuỗi có chìa (KeyId).
--   4. Đêm 1 luôn có 1 nhóm làm quen (Defs.TaskWarmup).
--   5. Bốc theo quota khu × chính/phụ (Config.Task.QuotaByNight); thiếu thì lấy bù khu khác,
--      rồi mới cho lặp mẫu (trừ mẫu có bước chung ở 41).
--   6. Trong nhóm được bốc, bước có ChonNgauNhien = k thì chỉ bật k vật.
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
			if node:GetAttribute("On") == true then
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
	for _, node in shared or {} do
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

function TaskPicker.Pick(night: number, seed: number, nodes: { Instance }): { Pick }
	local rng = Random.new(seed)
	local list, shared = collect(nodes, night)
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

	if night == 1 then
		for _, group in list do
			if table.find(Defs.TaskWarmup, group.id) then
				take(group, group.zone)
				break
			end
		end
	end

	for level = 1, 3 do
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

return TaskPicker
