--!strict
-- Services/World/WorldService (cụm K2 Thế giới)
-- Đọc vùng trên map theo World Contract (Zone, SafeZone) và ghi InSafeZone cho từng người chơi.
--
-- Lệnh debug (gõ vào chat):
--   /debug zone                         -- in khu và khu an toàn mình đang đứng
--   /debug zonewatch on|off             -- in ra mỗi khi mình đổi khu (dùng để thử A3.3)
--   /debug zonedraw [zone|safe|patrol|all] [giây]
--                                       -- tô Zone, SafeZone, tuyến PatrolZone (mặc định all, 30 giây)
--                                       -- cần bật nhóm vẽ trước: /debug draw world on
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

type Box = { cframe: CFrame, half: Vector3, part: BasePart }
type ZoneBox = Box & { id: number }
type SafeBox = Box & { id: string, exit: boolean }
type PatrolPoint = { order: number, pos: Vector3 }

local WorldService = {}

local DRAW_GROUP = "world"
local DRAW_DEFAULT_SECONDS = 30
local ZONE_COLORS: { [number]: Color3 } = {
	[1] = Color3.fromRGB(80, 160, 255),
	[2] = Color3.fromRGB(255, 200, 60),
	[3] = Color3.fromRGB(190, 90, 255),
}
local SAFE_COLOR = Color3.fromRGB(60, 220, 110) -- khu an toàn thường
local EXIT_COLOR = Color3.fromRGB(0, 255, 200) -- khu an toàn có cổng ra (Exit)
local PATROL_COLOR = Color3.fromRGB(255, 70, 70)

local services: { [string]: any } = {}
local zones: { ZoneBox } = {}
local safes: { SafeBox } = {}
local rebuildPending = false
local watching: { [Player]: boolean } = {}
local lastZone: { [Player]: number } = {}

-- Kiểm tra pos có nằm trong box không (xét theo khối hộp, tính cả khi part bị xoay)
local function inside(box: Box, pos: Vector3): boolean
	local p = box.cframe:PointToObjectSpace(pos)
	return math.abs(p.X) <= box.half.X and math.abs(p.Y) <= box.half.Y and math.abs(p.Z) <= box.half.Z
end

-- Đọc lại toàn bộ Zone và SafeZone từ tag
local function rebuild()
	table.clear(zones)
	table.clear(safes)

	for _,zone in CollectionService:GetTagged("Zone") do
		local id = zone:GetAttribute("ZoneId")
		if zone:IsA("BasePart") and typeof(id) == "number" then
			table.insert(zones, { cframe = zone.CFrame, half = zone.Size / 2, part = zone, id = id })
		else
			warn(`[WorldService] Zone sai: {zone:GetFullName()} (cần Part và ZoneId là số)`)
		end
	end

	for _, safezone in CollectionService:GetTagged("SafeZone") do
		local id = safezone:GetAttribute("SafeZoneId")
		if safezone:IsA("BasePart") and typeof(id) == "string" then
			table.insert(safes, {
				cframe = safezone.CFrame,
				half = safezone.Size / 2,
				part = safezone,
				id = id,
				exit = safezone:GetAttribute("Exit") == true,
			})
		else
			warn(`[WorldService] SafeZone sai: {safezone:GetFullName()} (cần Part và SafeZoneId là chuỗi)`)
		end
	end
end

-- Gắn hoặc gỡ nhiều tag cùng lúc chỉ đọc lại map một lần, ở cuối frame
local function scheduleRebuild()
	if rebuildPending then
		return
	end
	rebuildPending = true
	task.defer(function()
		rebuildPending = false
		rebuild()
	end)
end

local function rootOf(p: Player): BasePart?
	local char = p.Character
	if char == nil then
		return nil
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

-- Ghi InSafeZone cho từng người; người đang bật zonewatch thì in khi đổi khu
local function updatePlayers()
	for _, p in Players:GetPlayers() do
		local root = rootOf(p)
		local safe = root ~= nil and WorldService.IsSafe(root.Position)
		if p:GetAttribute("InSafeZone") ~= safe then
			p:SetAttribute("InSafeZone", safe)
		end

		if watching[p] and root then
			local zone = WorldService.ZoneOf(root.Position)
			local before = lastZone[p]
			if before ~= zone then
				lastZone[p] = zone
				print(`[WorldService] {p.Name}: khu {before or "?"} → {zone}`)
			end
		end
	end
end

-- Lệnh debug

local function zoneCommand(p: Player)
	local root = rootOf(p)
	if root == nil then
		error("Chưa có nhân vật")
	end
	local pos = root.Position
	local safeId = "không"
	for _, s in safes do
		if inside(s, pos) then
			safeId = if s.exit then `{s.id} (cổng ra)` else s.id
			break
		end
	end
	print(`[WorldService] {p.Name}: khu {WorldService.ZoneOf(pos)}, khu an toàn: {safeId}, InSafeZone = {p:GetAttribute("InSafeZone")}`)
end

local function zoneWatchCommand(p: Player, state: string?)
	if state ~= "on" and state ~= "off" then
		error("Cách dùng: /debug zonewatch on|off")
	end
	if state == "on" then
		watching[p] = true
	else
		watching[p] = nil
	end
	lastZone[p] = nil
end

-- Zone rất lớn (cao 160 stud) nên chỉ vẽ viền đáy ở độ cao chân người gõ lệnh, không tô kín
local function drawZones(y: number, seconds: number): number
	local DebugDraw = services.DebugDraw
	for _, z in zones do
		local color = ZONE_COLORS[z.id] or Color3.new(1, 1, 1)
		local localY = y - z.cframe.Position.Y
		local corners = {
			z.cframe:PointToWorldSpace(Vector3.new(-z.half.X, localY, -z.half.Z)),
			z.cframe:PointToWorldSpace(Vector3.new(z.half.X, localY, -z.half.Z)),
			z.cframe:PointToWorldSpace(Vector3.new(z.half.X, localY, z.half.Z)),
			z.cframe:PointToWorldSpace(Vector3.new(-z.half.X, localY, z.half.Z)),
		}
		for i = 1, 4 do
			DebugDraw.Line(DRAW_GROUP, corners[i], corners[i % 4 + 1], color, seconds)
		end
	end
	return #zones
end

local function drawSafes(seconds: number): number
	local DebugDraw = services.DebugDraw
	for _, s in safes do
		DebugDraw.Box(DRAW_GROUP, s.cframe, s.half * 2, if s.exit then EXIT_COLOR else SAFE_COLOR, seconds)
	end
	return #safes
end

-- PatrolZone là các điểm (Route, Order), không phải vùng: vẽ điểm và nối theo Order thành vòng
local function drawPatrol(seconds: number): number
	local DebugDraw = services.DebugDraw
	local routes: { [string]: { PatrolPoint } } = {}
	for _, inst in CollectionService:GetTagged("PatrolZone") do
		local route = inst:GetAttribute("Route")
		local order = inst:GetAttribute("Order")
		if inst:IsA("BasePart") and typeof(route) == "string" and typeof(order) == "number" then
			local list = routes[route]
			if list == nil then
				list = {}
				routes[route] = list
			end
			table.insert(list, { order = order, pos = inst.Position })
		else
			warn(`[WorldService] PatrolZone sai: {inst:GetFullName()} (cần Part, Route là chuỗi, Order là số)`)
		end
	end

	local count = 0
	for _, list in routes do
		table.sort(list, function(a: PatrolPoint, b: PatrolPoint)
			return a.order < b.order
		end)
		for i, point in list do
			DebugDraw.Sphere(DRAW_GROUP, point.pos, 1.5, PATROL_COLOR, seconds)
			if #list > 1 then
				DebugDraw.Line(DRAW_GROUP, point.pos, list[i % #list + 1].pos, PATROL_COLOR, seconds)
			end
		end
		count += #list
	end
	return count
end

local function zoneDrawCommand(p: Player, what: string?, secondsText: string?)
	local kind = what or "all"
	if kind ~= "zone" and kind ~= "safe" and kind ~= "patrol" and kind ~= "all" then
		error("Cách dùng: /debug zonedraw [zone|safe|patrol|all] [giây]")
	end
	if not services.DebugDraw.IsOn(DRAW_GROUP) then
		error(`Nhóm vẽ "{DRAW_GROUP}" đang tắt. Gõ /debug draw {DRAW_GROUP} on trước`)
	end
	local seconds = tonumber(secondsText) or DRAW_DEFAULT_SECONDS
	local root = rootOf(p)
	local y = if root then root.Position.Y - 2.5 else 5

	local parts: { string } = {}
	if kind == "zone" or kind == "all" then
		table.insert(parts, `Zone {drawZones(y, seconds)}`)
	end
	if kind == "safe" or kind == "all" then
		table.insert(parts, `SafeZone {drawSafes(seconds)}`)
	end
	if kind == "patrol" or kind == "all" then
		table.insert(parts, `PatrolZone {drawPatrol(seconds)} điểm`)
	end
	print(`[WorldService] Đã vẽ {table.concat(parts, ", ")} trong {seconds} giây`)
end

function WorldService.Init(s: { [string]: any })
	services = s
end

function WorldService.Start()
	rebuild()

	-- Đọc lại map khi gắn hoặc gỡ tag lúc game đang chạy
	for _, tag in { "Zone", "SafeZone" } do
		CollectionService:GetInstanceAddedSignal(tag):Connect(scheduleRebuild)
		CollectionService:GetInstanceRemovedSignal(tag):Connect(scheduleRebuild)
	end

	Players.PlayerRemoving:Connect(function(p: Player)
		watching[p] = nil
		lastZone[p] = nil
	end)

	services.DebugService.Register("zone", zoneCommand)
	services.DebugService.Register("zonewatch", zoneWatchCommand)
	services.DebugService.Register("zonedraw", zoneDrawCommand)

	task.spawn(function()
		while true do
			updatePlayers()
			task.wait(Config.World.SafeCheckSeconds)
		end
	end)
end

-- API công khai (docs/contracts.md)

-- Số khu (1, 2, 3) tại pos; trả 0 khi nằm ngoài mọi khu
function WorldService.ZoneOf(pos: Vector3): number
	for _, z in zones do
		if inside(z, pos) then
			return z.id
		end
	end
	return 0
end

-- Mọi object đang có tag; CollectionService luôn trả danh sách mới nhất nên tự đúng khi thêm hoặc xoá
function WorldService.Tagged(tag: string): { Instance }
	return CollectionService:GetTagged(tag)
end


-- Khu an toàn tại pos: (SafeZoneId, có cổng ra không). Ngoài mọi khu an toàn thì (nil, false)
function WorldService.SafeAt(pos: Vector3): (string?, boolean)
	for _, s in safes do
		if inside(s, pos) then
			return s.id, s.exit
		end
	end
	return nil, false
end


-- pos có nằm trong khu an toàn (41, 42, 33) không
function WorldService.IsSafe(pos: Vector3): boolean
	for _, s in safes do
		if inside(s, pos) then
			return true
		end
	end
	return false
end

return WorldService