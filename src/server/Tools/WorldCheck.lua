--!strict
-- Tools/WorldCheck (A3.2): kiểm tra map theo docs/World Contract.md, liệt kê thứ Builder cần sửa.
-- Chạy trong Command Bar của Studio (chế độ Edit, map đang mở), chỉ đọc, không sửa gì:
--      require(game.ServerScriptService.Tools.WorldCheck)()
--      require(game.ServerScriptService.Tools.WorldCheck)({ select = true })  -- chọn sẵn các vật lỗi
-- Kết quả in ra Output theo từng tòa: [LỖI] là sai chắc chắn, [NGHI VẤN] là cần người xem lại.
-- Sửa luật ở bảng RULES và các bảng bên dưới khi World Contract đổi.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Selection = game:GetService("Selection")

type AttrRule = { name: string, kind: string, optional: boolean?, values: { any }? }
type TagRule = { classes: { string }, attrs: { AttrRule }, primaryPart: boolean? }

local function attr(name: string, kind: string, values: { any }?): AttrRule
	return { name = name, kind = kind, values = values }
end
local function optional(name: string, kind: string): AttrRule
	return { name = name, kind = kind, optional = true }
end

local PART = { "BasePart" }
local PART_OR_MODEL = { "BasePart", "Model" }

-- Tag -> loại vật được gắn và Attribute bắt buộc (World Contract, mục Bảng tag)
local RULES: { [string]: TagRule } = {
	Zone = { classes = PART, attrs = { attr("ZoneId", "number", { 1, 2, 3 }) } },
	SafeZone = { classes = PART, attrs = { attr("SafeZoneId", "string", { "41", "42", "33" }), attr("Exit", "boolean") } },
	Building = { classes = PART, attrs = { attr("BuildingId", "string"), attr("Zone", "number", { 1, 2, 3 }) } },
	LightZone = { classes = PART, attrs = { attr("Zone", "number", { 1, 2, 3 }) } },
	PatrolZone = { classes = PART, attrs = { attr("Zone", "number", { 1, 2, 3 }), attr("Route", "string"), attr("Order", "number") } },
	DarkNode = { classes = PART, attrs = { attr("Zone", "number", { 1, 2, 3 }), optional("Building", "string") } },
	TaskNode = {
		classes = PART_OR_MODEL,
		attrs = {
			attr("MauTask", "string"),
			attr("Nhom", "string"),
			attr("Step", "number"),
			attr("Dem", "string"),
			attr("Building", "string"),
			attr("Zone", "number", { 1, 2, 3 }),
			optional("NodeId", "string"),
		},
	},
	HidingSpot = { classes = { "Model" }, primaryPart = true, attrs = { attr("Kind", "string", { "Locker", "Bed", "Toilet" }) } },
	Door = { classes = { "Model" }, primaryPart = true, attrs = { attr("Locked", "boolean"), attr("Building", "string") } },
	Window = { classes = PART, attrs = { attr("Building", "string") } },
	CoffeeMachine = { classes = PART_OR_MODEL, attrs = {} },
	ItemSpawn = { classes = PART, attrs = { attr("Building", "string"), optional("Zone", "number") } },
	LoreSpawn = { classes = PART_OR_MODEL, attrs = { attr("LoreId", "string") } },
	EventStation = { classes = PART_OR_MODEL, attrs = { attr("Event", "string", { "PowerFix", "RollCall", "Siren" }), attr("Role", "string") } },
	PowerGrid = { classes = PART_OR_MODEL, attrs = { optional("Zone", "number"), optional("Building", "string") } },
	FlickerLight = { classes = PART_OR_MODEL, attrs = {} },
}

-- Tag do code tự gắn, Builder không gắn tay
local CODE_TAGS = { Interactable = true, TaskStep = true }
-- Mỗi vật tối đa một tag tương tác giữ E
local INTERACT_TAGS = { "TaskNode", "HidingSpot", "Door", "CoffeeMachine", "ItemSpawn", "LoreSpawn", "EventStation" }
-- Attribute phải duy nhất trên toàn map
local UNIQUE = { TaskNode = "NodeId", LoreSpawn = "LoreId" }

-- Tòa vào được theo khu (World Contract, mục Theo khu)
local BUILDINGS_BY_ZONE: { [number]: { string } } = {
	[1] = { "01", "02", "07", "10" },
	[2] = { "11", "12", "16", "17", "18", "21", "22" },
	[3] = { "23", "24", "25", "27", "28", "29", "30", "31", "32" },
}
local MIN_PER_TASK_BUILDING: { [string]: number } = { HidingSpot = 2, Door = 2 } -- tòa có task
local OVERLAP_STUDS = 1 -- hai TaskNode gần hơn thế coi là chồng chỗ
local COFFEE_EXPECTED = 8
local LORE_EXPECTED = 4
local EVENT_ROLES: { [string]: { string } } = { PowerFix = { "Breaker", "Fuse" }, Siren = { "HoldDoor", "HoldDoor" }, RollCall = { "Slot" } }

type Report = { [string]: { errors: { string }, warnings: { string } } }

local function isA(instance: Instance, classes: { string }): boolean
	for _, class in classes do
		if instance:IsA(class) then
			return true
		end
	end
	return false
end

local function positionOf(instance: Instance): Vector3?
	if instance:IsA("Model") then
		return instance:GetPivot().Position
	elseif instance:IsA("BasePart") then
		return instance.Position
	end
	return nil
end

local function insideBox(part: BasePart, pos: Vector3): boolean
	local p = part.CFrame:PointToObjectSpace(pos)
	local half = part.Size / 2
	return math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z
end

local function short(instance: Instance): string
	return (instance:GetFullName():gsub("^Workspace%.", ""))
end

return function(options: { select: boolean? }?)
	local report: Report = {}
	local flagged: { Instance } = {}

	local function bucket(key: string)
		if report[key] == nil then
			report[key] = { errors = {}, warnings = {} }
		end
		return report[key]
	end
	local function err(key: string, text: string, instance: Instance?)
		table.insert(bucket(key).errors, text)
		if instance then
			table.insert(flagged, instance)
		end
	end
	local function warning(key: string, text: string, instance: Instance?)
		table.insert(bucket(key).warnings, text)
		if instance then
			table.insert(flagged, instance)
		end
	end

	-- Tòa (Building volume) để biết vật nằm trong tòa nào khi vật không ghi Attribute Building
	local volumes: { [string]: BasePart? } = {}
	for _, part in CollectionService:GetTagged("Building") do
		local id = part:GetAttribute("BuildingId")
		if part:IsA("BasePart") and typeof(id) == "string" then
			if volumes[id] then
				warning("Tòa " .. id, `Có 2 khối Building cùng BuildingId "{id}" (được nếu tòa gồm nhiều khối): {short(part)}`, part)
			end
			volumes[id] = part
		end
	end
	local function buildingOf(instance: Instance): string?
		local value = instance:GetAttribute("Building")
		if typeof(value) == "string" then
			return value
		end
		local pos = positionOf(instance)
		if pos then
			for id, part in volumes do
				if insideBox(part, pos) then
					return id
				end
			end
		end
		return nil
	end
	local function keyOf(instance: Instance): string
		local id = buildingOf(instance)
		return if id then "Tòa " .. id else "Toàn map"
	end

	-- 1. Tag lạ (gõ sai tên hoặc tag rác từ asset)
	local junk = 0
	for _, tag in CollectionService:GetAllTags() do
		local count = #CollectionService:GetTagged(tag)
		if RULES[tag] == nil and not CODE_TAGS[tag] and count > 0 then
			if string.match(tag, "^[%a_][%w_]*$") then
				warning("Toàn map", `Tag không có trong World Contract: "{tag}" ({count} vật). Gõ sai tên hoặc tag rác thì xoá`)
			else
				junk += 1 -- tag của plugin/asset (có dấu ":", "-"...), không phải tag gõ tay
			end
		end
	end
	if junk > 0 then
		warning("Toàn map", `{junk} tag lạ của plugin/asset (tên có ký tự đặc biệt), nên dọn để không lẫn`)
	end

	-- 2. Từng vật có tag: loại vật, PrimaryPart, Attribute
	local seenValues: { [string]: { [string]: Instance } } = {}
	local outdoorWarned: { [string]: boolean } = {}
	for tag, rule in RULES do
		for _, instance in CollectionService:GetTagged(tag) do
			if not instance:IsDescendantOf(workspace) then
				continue
			end
			local key = keyOf(instance)
			local where = `{tag} {short(instance)}`
			if instance:IsA("Light") then
				err(key, `{where}: gắn tag lên Light, phải gắn lên Part/Model chứa bóng đèn`, instance)
				continue
			end
			if not isA(instance, rule.classes) then
				err(key, `{where}: là {instance.ClassName}, cần {table.concat(rule.classes, " hoặc ")}`, instance)
			end
			if rule.primaryPart and instance:IsA("Model") and instance.PrimaryPart == nil then
				err(key, `{where}: Model chưa đặt PrimaryPart`, instance)
			end
			for _, a in rule.attrs do
				local value = instance:GetAttribute(a.name)
				if value == nil then
					if not a.optional then
						err(key, `{where}: thiếu Attribute {a.name} ({a.kind})`, instance)
					end
				elseif typeof(value) ~= a.kind then
					err(key, `{where}: {a.name} là {typeof(value)}, cần {a.kind}`, instance)
				elseif a.values and not table.find(a.values, value) then
					local allowed = {}
					for _, v in a.values do
						table.insert(allowed, tostring(v))
					end
					err(key, `{where}: {a.name} = {tostring(value)} không hợp lệ (chỉ {table.concat(allowed, ", ")})`, instance)
				end
			end
			local uniqueName = UNIQUE[tag]
			local uniqueValue = uniqueName and instance:GetAttribute(uniqueName)
			if uniqueName and typeof(uniqueValue) == "string" then
				seenValues[tag] = seenValues[tag] or {}
				local other = seenValues[tag][uniqueValue]
				if other then
					err(key, `{where}: {uniqueName} "{uniqueValue}" trùng với {short(other)}`, instance)
				else
					seenValues[tag][uniqueValue] = instance
				end
			end
			local building = instance:GetAttribute("Building")
			if typeof(building) == "string" and volumes[building] == nil and not outdoorWarned[building] then
				outdoorWarned[building] = true
				warning(key, `Có vật ghi Building = "{building}" nhưng không có khối Building mang BuildingId này `
					.. `(chòi, ngoài trời thì bỏ qua; tòa vào được thì thêm khối Building). Ví dụ: {where}`, instance)
			end
		end
	end

	-- 2b. Nhóm ứng viên đủ bước theo mẫu (Kế hoạch random task, Bước 4); bước chung ở 41 có Nhom = "*"
	local okDefs, Defs = pcall(require, ReplicatedStorage.Shared.Defs)
	if not okDefs then
		err("Toàn map", `Không đọc được Shared.Defs: {tostring(Defs)}`)
	else
		local groups: { [string]: { template: string, building: string, steps: { [number]: boolean } } } = {}
		local shared: { [string]: { [number]: boolean } } = {}
		for _, node in CollectionService:GetTagged("TaskNode") do
			local template, group, step = node:GetAttribute("MauTask"), node:GetAttribute("Nhom"), node:GetAttribute("Step")
			if not node:IsDescendantOf(workspace) or typeof(template) ~= "string" or typeof(group) ~= "string" or typeof(step) ~= "number" then
				continue
			end
			if Defs.Tasks[template] == nil then
				err(keyOf(node), `TaskNode {short(node)}: MauTask "{template}" không có trong Defs.Tasks`, node)
			elseif group == "*" then
				shared[template] = shared[template] or {}
				shared[template][step] = true
			else
				groups[group] = groups[group] or { template = template, building = tostring(node:GetAttribute("Building")), steps = {} }
				groups[group].steps[step] = true
			end
		end
		for id, group in groups do
			local missing = {}
			for step = 1, #Defs.Tasks[group.template].Steps do
				if not group.steps[step] and not (shared[group.template] and shared[group.template][step]) then
					table.insert(missing, tostring(step))
				end
			end
			if #missing > 0 then
				err("Tòa " .. group.building, `Nhóm task {id} (mẫu {group.template}) thiếu bước {table.concat(missing, ", ")}`)
			end
		end

		-- 2c. Bước bẻ khoá / mở cửa (Lockpick, OpensDoor): DoorService chỉ đóng, khoá cửa khi node có MoDauDem = true
		-- và VatPath (tính từ Workspace.CaTrucCuoi) trỏ tới Model tag Door
		local root = workspace:FindFirstChild("CaTrucCuoi")
		for _, node in CollectionService:GetTagged("TaskNode") do
			local def = Defs.Tasks[node:GetAttribute("MauTask") :: any]
			local step = node:GetAttribute("Step")
			local stepDef = if def and typeof(step) == "number" then def.Steps[step] else nil
			if not node:IsDescendantOf(workspace) or not stepDef or not (stepDef.Lockpick or stepDef.OpensDoor) then
				continue
			end
			local where = `TaskNode {short(node)} (bẻ khoá / mở cửa)`
			if node:GetAttribute("MoDauDem") ~= true then
				err(keyOf(node), `{where}: thiếu MoDauDem = true, cửa không đóng khoá đầu đêm`, node)
			end
			local path = node:GetAttribute("VatPath")
			local target: Instance? = root
			if typeof(path) == "string" then
				for name in string.gmatch(path, "[^%.]+") do
					target = if target then target:FindFirstChild(name) else nil
				end
			end
			if typeof(path) ~= "string" or target == nil then
				err(keyOf(node), `{where}: VatPath "{tostring(path)}" không trỏ tới vật nào trong CaTrucCuoi`, node)
			elseif not CollectionService:HasTag(target, "Door") then
				err(keyOf(node), `{where}: VatPath trỏ tới {short(target)} không mang tag Door`, node)
			end
		end

		-- 2d. Hai TaskNode chồng chỗ: cùng đêm thì hai dấu E đè nhau; khác đêm (dùng chung vật) có thể cố ý
		local placed: { { node: Instance, pos: Vector3 } } = {}
		for _, node in CollectionService:GetTagged("TaskNode") do
			if node:IsDescendantOf(workspace) and node:IsA("PVInstance") then
				table.insert(placed, { node = node, pos = (node :: PVInstance):GetPivot().Position })
			end
		end
		for i = 1, #placed do
			for j = i + 1, #placed do
				local a, b = placed[i], placed[j]
				if (a.pos - b.pos).Magnitude < OVERLAP_STUDS then
					local function label(n: Instance): string
						return `{short(n)} (Nhom {tostring(n:GetAttribute("Nhom"))}, Dem "{tostring(n:GetAttribute("Dem"))}")`
					end
					warning(keyOf(a.node), `TaskNode chồng chỗ (< {OVERLAP_STUDS} stud): {label(a.node)} và {label(b.node)}. `
						.. `Khác đêm, dùng chung vật thì bỏ qua`, a.node)
				end
			end
		end
	end

	-- 3. Nhiều tag tương tác trên một vật
	local interactCount: { [Instance]: { string } } = {}
	for _, tag in INTERACT_TAGS do
		for _, instance in CollectionService:GetTagged(tag) do
			interactCount[instance] = interactCount[instance] or {}
			table.insert(interactCount[instance], tag)
		end
	end
	for instance, tags in interactCount do
		if #tags > 1 then
			err(keyOf(instance), `{short(instance)}: có {#tags} tag tương tác ({table.concat(tags, ", ")}), chỉ được 1`, instance)
		end
	end

	-- 3b. Chỗ trốn (mục "Dựng chỗ trốn"): HidePoint vô hình, cửa Door1/Door2 có bản lề, không lồng tag
	for _, spot in CollectionService:GetTagged("HidingSpot") do
		if not spot:IsA("Model") or not spot:IsDescendantOf(workspace) then
			continue
		end
		local key = keyOf(spot)
		local where = `HidingSpot {short(spot)}`
		local kind = spot:GetAttribute("Kind")

		local point = spot.PrimaryPart
		if point and (point.Transparency < 1 or point.CanCollide) then
			warning(key, `{where}: PrimaryPart "{point.Name}" nên là HidePoint vô hình (Transparency = 1, tắt CanCollide), `
				.. `nếu không nhân vật có thể bị đặt lọt vào đồ vật. Đã thử trong game thấy đúng thì bỏ qua`, point)
		end

		local doors = 0
		for _, name in { "Door1", "Door2" } do
			local found = spot:FindFirstChild(name)
			if found and (found:IsA("BasePart") or found:IsA("Model")) then
				local door = found :: PVInstance
				doors += 1
				if CollectionService:HasTag(door, "Door") then
					err(key, `{where}: {name} đang mang tag Door; cửa chỗ trốn phải gỡ tag này`, door)
				end
				local centre = if found:IsA("Model")
					then (found :: Model):GetBoundingBox().Position
					else (found :: BasePart).Position
				if (door:GetPivot().Position - centre).Magnitude < 0.3 then
					warning(key, `{where}: pivot của {name} đang ở giữa cánh cửa, chưa dời ra bản lề (Edit Pivot)`, door)
				end
			end
		end
		if kind == "Locker" and doors == 0 then
			err(key, `{where}: tủ chưa có cánh Door1`, spot)
		elseif kind == "Toilet" and doors == 0 then
			err(key, `{where}: buồng vệ sinh chưa có cửa Door1 (gom cửa buồng vào Model chỗ trốn)`, spot)
		end

		for _, inner in spot:GetDescendants() do
			if CollectionService:HasTag(inner, "HidingSpot") then
				err(key, `{where}: bên trong còn {short(inner)} mang tag HidingSpot (tag cũ chưa gỡ)`, inner)
			end
		end
	end

	-- 4. Theo tòa: có khối Building, đủ chỗ trốn và lối ra ở tòa có task
	local taskBuildings: { [string]: boolean } = {}
	for _, node in CollectionService:GetTagged("TaskNode") do
		local id = buildingOf(node)
		if id then
			taskBuildings[id] = true
		end
	end
	local counts: { [string]: { [string]: number? }? } = {}
	for tag in MIN_PER_TASK_BUILDING do
		for _, instance in CollectionService:GetTagged(tag) do
			local id = buildingOf(instance)
			if id then
				local byTag = counts[id] or {}
				counts[id] = byTag
				byTag[tag] = (byTag[tag] or 0) + 1
			end
		end
	end
	local expected: { [string]: number } = {}
	for zone, ids in BUILDINGS_BY_ZONE do
		for _, id in ids do
			expected[id] = zone
		end
	end
	for id in taskBuildings do
		expected[id] = expected[id] or 0
	end
	for id, zone in expected do
		local key = "Tòa " .. id
		local volume = volumes[id]
		if volume == nil and zone > 0 then
			err(key, `Chưa có khối Building (BuildingId = "{id}", Zone = {zone})`)
		elseif volume and zone > 0 and volume:GetAttribute("Zone") ~= zone then
			warning(key, `Khối Building có Zone = {tostring(volume:GetAttribute("Zone"))}, contract ghi khu {zone}`, volume)
		end
		-- Luật 2 chỗ trốn, 2 lối ra chỉ áp cho tòa vào được (có khối Building), trừ khu an toàn
		if taskBuildings[id] and volume and not table.find({ "41", "42", "33" }, id) then
			for tag, minimum in MIN_PER_TASK_BUILDING do
				local byTag = counts[id]
				local have = (byTag and byTag[tag]) or 0
				if have < minimum then
					err(key, `Tòa có task nhưng chỉ có {have}/{minimum} {tag}`)
				end
			end
		end
	end

	-- 5. Số lượng toàn map
	local safeIds: { [string]: Instance? } = {}
	for _, part in CollectionService:GetTagged("SafeZone") do
		local id = part:GetAttribute("SafeZoneId")
		if typeof(id) == "string" then
			safeIds[id] = part
		end
	end
	for _, id in { "41", "42", "33" } do
		local part = safeIds[id]
		if part == nil then
			err("Tòa " .. id, `Chưa có SafeZone (SafeZoneId = "{id}")`)
		elseif (id == "41" or id == "42") and part:GetAttribute("Exit") ~= true then
			err("Tòa " .. id, `SafeZone {id} phải có Exit = true (nhà bảo vệ)`, part)
		end
	end
	local zonesFound: { [number]: boolean } = {}
	for _, part in CollectionService:GetTagged("Zone") do
		local id = part:GetAttribute("ZoneId")
		if typeof(id) == "number" then
			zonesFound[id] = true
		end
	end
	for zone = 1, 3 do
		if not zonesFound[zone] then
			err("Toàn map", `Chưa có khối Zone cho khu {zone}`)
		end
	end
	local coffee = #CollectionService:GetTagged("CoffeeMachine")
	if coffee < COFFEE_EXPECTED then
		warning("Toàn map", `CoffeeMachine: {coffee}, GDD ghi khoảng {COFFEE_EXPECTED} máy`)
	end
	local lore = #CollectionService:GetTagged("LoreSpawn")
	if lore < LORE_EXPECTED then
		warning("Toàn map", `LoreSpawn: {lore}/{LORE_EXPECTED} (4 khu bí mật 04, 06, 39, 35)`)
	end
	local roles: { [string]: { string } } = {}
	for _, station in CollectionService:GetTagged("EventStation") do
		local event, role = station:GetAttribute("Event"), station:GetAttribute("Role")
		if typeof(event) == "string" and typeof(role) == "string" then
			roles[event] = roles[event] or {}
			table.insert(roles[event], role)
		end
	end
	for event, needed in EVENT_ROLES do
		local have = table.clone(roles[event] or {})
		for _, role in needed do
			local i = table.find(have, role)
			if i then
				table.remove(have, i)
			else
				err("Toàn map", `EventStation {event} thiếu Role = "{role}"`)
			end
		end
	end
	local routes: { [number]: { [string]: { number } } } = {}
	for _, point in CollectionService:GetTagged("PatrolZone") do
		local zone, route, order = point:GetAttribute("Zone"), point:GetAttribute("Route"), point:GetAttribute("Order")
		if typeof(zone) == "number" and typeof(route) == "string" and typeof(order) == "number" then
			routes[zone] = routes[zone] or {}
			routes[zone][route] = routes[zone][route] or {}
			if table.find(routes[zone][route], order) then
				err("Toàn map", `PatrolZone tuyến {route}: trùng Order {order}`, point)
			end
			table.insert(routes[zone][route], order)
		end
	end
	for zone = 1, 3 do
		if routes[zone] == nil then
			warning("Toàn map", `Khu {zone} chưa có tuyến tuần tra (PatrolZone)`)
		end
	end

	-- 6. Đèn chưa có tag (nghi vấn): không có PowerGrid/FlickerLight ở chính nó hay cha, không nằm trong SafeZone
	local safeParts: { BasePart } = {}
	for _, part in CollectionService:GetTagged("SafeZone") do
		if part:IsA("BasePart") then
			table.insert(safeParts, part)
		end
	end
	local untagged = 0
	for _, light in workspace:GetDescendants() do
		if light:IsA("Light") then
			local holder: Instance? = light.Parent
			local tagged = false
			local node: Instance? = holder
			while node and node ~= workspace do
				if CollectionService:HasTag(node, "PowerGrid") or CollectionService:HasTag(node, "FlickerLight") then
					tagged = true
					break
				end
				node = node.Parent
			end
			local pos = holder and positionOf(holder)
			local inSafe = false
			if pos then
				for _, part in safeParts do
					if insideBox(part, pos) then
						inSafe = true
						break
					end
				end
			end
			if not tagged and not inSafe and holder and not holder:IsDescendantOf(workspace.CurrentCamera) then
				untagged += 1
				warning(keyOf(holder), `Đèn chưa có PowerGrid/FlickerLight: {short(holder)} (cố ý để luôn sáng thì bỏ qua)`, holder)
			end
		end
	end

	-- In kết quả: Toàn map trước, rồi từng tòa theo số
	local keys = {}
	for key in report do
		table.insert(keys, key)
	end
	table.sort(keys, function(a, b)
		if a == "Toàn map" then
			return true
		elseif b == "Toàn map" then
			return false
		end
		return a < b
	end)
	local totalErrors, totalWarnings = 0, 0
	print("========== WorldCheck: kiểm tra map theo World Contract ==========")
	for _, key in keys do
		local entry = report[key]
		if #entry.errors + #entry.warnings > 0 then
			print(`--- {key}: {#entry.errors} lỗi, {#entry.warnings} nghi vấn`)
			for _, text in entry.errors do
				print("  [LỖI] " .. text)
			end
			for _, text in entry.warnings do
				print("  [NGHI VẤN] " .. text)
			end
			totalErrors += #entry.errors
			totalWarnings += #entry.warnings
		end
	end
	print(`========== Tổng: {totalErrors} lỗi, {totalWarnings} nghi vấn ({untagged} đèn chưa tag) ==========`)
	if options and options.select then
		Selection:Set(flagged)
		print(`Đã chọn {#flagged} vật trong Explorer`)
	end
	return report
end
