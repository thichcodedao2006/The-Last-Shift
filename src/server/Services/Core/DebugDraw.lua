--!strict
-- Services/Core/DebugDraw (cụm K1 Nền tảng)
-- Vẽ hình debug (giống Gizmos của Unity) để thấy những thứ vô hình: bán kính, nón nhìn, đường đi.
--
-- 1. Vẽ từ code của cụm mình (tham số đầu là tên nhóm do cụm tự đặt):
--      Services.DebugDraw.Sphere("vision", pos, 40)
--      Services.DebugDraw.Cone("vision", eyePos, lookDir, 60, 40, Color3.new(1, 0, 0))
--    Nhóm đang tắt thì hàm không làm gì. Màu (mặc định trắng) và số giây hiện
--    (mặc định 1) là tùy chọn. Tính toán tốn kém thì kiểm tra DebugDraw.IsOn(nhóm) trước.
--
-- 2. Bật/tắt trong game (chat):
--      /debug draw                  -- xem nhóm nào đang bật, nhóm nào đã có
--      /debug draw vision on|off
--      /debug draw all on|off
--      /debug drawtest              -- vẽ thử 4 loại hình trước mặt mình
--    Mặc định mọi nhóm tắt. Vẽ trên server nên mọi người trong server cùng thấy.
--
-- 3. Vết chân người chơi (thời gian thực):
--      /debug draw trail [tên]      -- vẽ đường người đó đi (bỏ tên = chính mình)
--      /debug draw trail [tên] off  -- tắt và xoá vết của người đó; /debug draw trail all off: tắt hết
--
-- 4. Ghi tuyến tuần tra (cho Designer đi và đánh dấu, rồi gửi Output để đặt PatrolZone):
--      /debug route add             -- đánh dấu chỗ mình đang đứng là điểm kế tiếp của tuyến
--      /debug route done [tên tuyến] [khu]  -- kết thúc: in danh sách điểm ra Output, bắt đầu tuyến mới
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local DebugDraw = {}

local DEFAULT_COLOR = Color3.new(1, 1, 1)
local DEFAULT_SECONDS = 1
local TRANSPARENCY = 0.5
local LINE_THICKNESS = 0.15 -- stud
local CONE_EDGES = 8 -- số cạnh nối từ đỉnh nón ra vành
local CONE_RING_SEGMENTS = 16 -- số đoạn của vành nón
local MAX_SHAPES = 300 -- quá số này thì xoá hình cũ nhất, tránh lag
local TEST_SECONDS = 10
local KEEP_MAX = 600 -- vết chân, tuyến: mỗi người giữ tối đa bấy nhiêu hình, quá thì xoá cái cũ nhất
local TRAIL_STEP = 2 -- stud: đi được bấy nhiêu thì vẽ thêm một đoạn vết
local TRAIL_TICK = 0.1 -- giây: nhịp ghi vết
local FOOT_OFFSET = 3 -- stud: vết vẽ thấp hơn HumanoidRootPart bấy nhiêu (gần chân)
local TRAIL_COLORS = {
	Color3.fromRGB(255, 220, 60),
	Color3.fromRGB(80, 220, 255),
	Color3.fromRGB(255, 110, 200),
	Color3.fromRGB(140, 255, 120),
}
local ROUTE_COLOR = Color3.fromRGB(255, 140, 0)

local Services: any
local folder: Folder
local enabled: { [string]: boolean } = {} -- nhóm đang bật
local seen: { [string]: boolean } = {} -- nhóm đã từng gọi hàm vẽ
local shapes: { HandleAdornment } = {} -- hình đang hiện, cũ nhất ở đầu
local kept: { [string]: { HandleAdornment } } = {} -- hình giữ tới khi xoá (vết chân, tuyến), theo khoá
local keepKey: string? = nil -- đang vẽ vào nhóm giữ lâu nào (nil = hình thường, tự xoá)

-- Kiểm tra nhóm có đang bật không, đồng thời ghi nhận tên nhóm để /debug draw liệt kê
local function shouldDraw(group: string): boolean
	seen[group] = true
	return enabled[group] == true
end

-- Gắn hình vào map, quản lý số lượng và tự xoá sau `seconds` giây
local function track(shape: HandleAdornment, color: Color3, seconds: number)
	local key = keepKey
	if key then
		-- Hình giữ lâu: không tự xoá, không bị đẩy ra bởi các nhóm vẽ thường (nón nhìn vẽ rất nhiều)
		local list = kept[key] or {}
		kept[key] = list
		if #list >= KEEP_MAX then
			local oldest = table.remove(list, 1)
			if oldest then
				oldest:Destroy()
			end
		end
		table.insert(list, shape)
		shape.Adornee = workspace.Terrain
		shape.AlwaysOnTop = true
		shape.Color3 = color
		shape.Transparency = TRANSPARENCY
		shape.Parent = folder
		return
	end
	if #shapes >= MAX_SHAPES then
		local oldest = table.remove(shapes, 1)
		if oldest then
			oldest:Destroy()
		end
	end
	table.insert(shapes, shape)

	-- Adornment là hình chỉ để nhìn: không va chạm, raycast không trúng.
	-- Gắn vào Terrain (nằm ở gốc toạ độ) nên CFrame của hình chính là toạ độ thế giới.
	shape.Adornee = workspace.Terrain
	shape.AlwaysOnTop = true -- thấy xuyên tường
	shape.Color3 = color
	shape.Transparency = TRANSPARENCY
	shape.Parent = folder

	task.delay(seconds, function()
		local i = table.find(shapes, shape)
		if i then
			table.remove(shapes, i)
		end
		shape:Destroy()
	end)
end

local function clearShapes()
	for _, shape in shapes do
		shape:Destroy()
	end
	table.clear(shapes)
end

-- CFrame đặt tại `from`, nhìn về `to`. Khi nhìn gần thẳng đứng thì đổi vector "lên" để không lỗi.
local function lookAt(from: Vector3, to: Vector3): CFrame
	local dir = (to - from).Unit
	local up = if math.abs(dir.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
	return CFrame.lookAt(from, to, up)
end

-- Các hàm vẽ thật, không kiểm tra nhóm (drawtest dùng thẳng)

local function drawSphere(pos: Vector3, radius: number, color: Color3, seconds: number)
	local sphere = Instance.new("SphereHandleAdornment")
	sphere.Radius = radius
	sphere.CFrame = CFrame.new(pos)
	track(sphere, color, seconds)
end

local function drawBox(cframe: CFrame, size: Vector3, color: Color3, seconds: number)
	local box = Instance.new("BoxHandleAdornment")
	box.Size = size
	box.CFrame = cframe
	track(box, color, seconds)
end

-- Đường thẳng là một hộp rất mảnh nằm giữa 2 điểm
local function drawLine(from: Vector3, to: Vector3, color: Color3, seconds: number)
	local length = (to - from).Magnitude
	if length < 0.01 then
		return
	end
	drawBox(lookAt((from + to) / 2, to), Vector3.new(LINE_THICKNESS, LINE_THICKNESS, length), color, seconds)
end

-- Nón khung dây: đỉnh ở `origin`, hướng `direction`, góc mở `angle` độ (cả nón), dài `range`
local function drawCone(
	origin: Vector3,
	direction: Vector3,
	angle: number,
	range: number,
	color: Color3,
	seconds: number
)
	if direction.Magnitude < 0.001 then
		return
	end
	local half = math.rad(math.clamp(angle, 1, 179) / 2)
	local basis = lookAt(origin, origin + direction)
	local center = origin + basis.LookVector * range * math.cos(half)
	local ringRadius = range * math.sin(half)

	local function ringPoint(t: number): Vector3
		return center + (basis.RightVector * math.cos(t) + basis.UpVector * math.sin(t)) * ringRadius
	end

	for i = 1, CONE_EDGES do
		drawLine(origin, ringPoint(2 * math.pi * i / CONE_EDGES), color, seconds)
	end
	for i = 1, CONE_RING_SEGMENTS do
		local a = 2 * math.pi * (i - 1) / CONE_RING_SEGMENTS
		local b = 2 * math.pi * i / CONE_RING_SEGMENTS
		drawLine(ringPoint(a), ringPoint(b), color, seconds)
	end
end

-- Lệnh chat

-- Vẽ vào nhóm giữ lâu `key` (hình không tự xoá)
local function keepDrawing(key: string, draw: () -> ())
	keepKey = key
	draw()
	keepKey = nil
end

local function clearKept(key: string)
	for _, shape in kept[key] or {} do
		shape:Destroy()
	end
	kept[key] = nil
end

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Tìm người chơi theo tên (khớp một phần, không phân biệt hoa thường); nil nếu không có
local function findPlayer(name: string): Player?
	local lower = string.lower(name)
	for _, p in Players:GetPlayers() do
		if string.lower(p.Name):find(lower, 1, true) or string.lower(p.DisplayName):find(lower, 1, true) then
			return p
		end
	end
	return nil
end

-- Vết chân

type Trail = { last: Vector3?, color: Color3 }
local trails: { [Player]: Trail } = {}
local trailColorIndex = 0

local function trailKey(p: Player): string
	return "trail:" .. p.UserId
end

local function startTrail(p: Player)
	if trails[p] then
		return
	end
	trailColorIndex = trailColorIndex % #TRAIL_COLORS + 1
	trails[p] = { last = nil, color = TRAIL_COLORS[trailColorIndex] }
end

local function stopTrail(p: Player)
	trails[p] = nil
	clearKept(trailKey(p))
end

local function stepTrails()
	for p, trail in trails do
		local root = rootOf(p)
		if root == nil then
			trail.last = nil -- chết/hồi sinh: không nối vết qua chỗ dịch chuyển
			continue
		end
		local foot = root.Position - Vector3.new(0, FOOT_OFFSET, 0)
		local last = trail.last
		if last == nil then
			trail.last = foot
		elseif (foot - last).Magnitude >= TRAIL_STEP then
			keepDrawing(trailKey(p), function()
				drawLine(last, foot, trail.color, 0)
			end)
			trail.last = foot
		end
	end
end

-- /debug draw trail [tên] [off] · /debug draw trail all off
local function trailCommand(p: Player, nameOrState: string?, state: string?)
	if nameOrState == "all" and state == "off" then
		for other in trails do
			stopTrail(other)
		end
		print("[DebugDraw] Tắt mọi vết chân")
		return
	end
	local target = p
	if nameOrState == "off" or nameOrState == "on" then
		state = nameOrState
	elseif nameOrState then
		local found = findPlayer(nameOrState)
		if found == nil then
			error(`Không có người chơi tên "{nameOrState}"`)
		end
		target = found
	end
	if state == "off" then
		stopTrail(target)
		print(`[DebugDraw] Tắt vết chân của {target.Name}`)
	else
		startTrail(target)
		print(`[DebugDraw] Vẽ vết chân của {target.Name} (tắt: /debug draw trail {target.Name} off)`)
	end
end

-- Ghi tuyến tuần tra

local routes: { [Player]: { Vector3 } } = {} -- điểm đã đánh dấu của từng người, theo thứ tự

local function routeKey(p: Player): string
	return "route:" .. p.UserId
end

-- Mặt sàn ngay dưới người chơi (bỏ qua nhân vật)
local function groundUnder(p: Player, root: BasePart): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { folder }
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(exclude, other.Character)
		end
	end
	params.FilterDescendantsInstances = exclude
	local hit = workspace:Raycast(root.Position, Vector3.new(0, -20, 0), params)
	return if hit then hit.Position else root.Position - Vector3.new(0, FOOT_OFFSET, 0)
end

local function fmt(v: Vector3): string
	return string.format("%.1f, %.1f, %.1f", v.X, v.Y, v.Z)
end

-- /debug route add | done [tên tuyến] [khu]
local function routeCommand(p: Player, action: string?, routeName: string?, zone: string?)
	if action == "add" then
		local root = rootOf(p) or error("Chưa có nhân vật")
		local list = routes[p]
		if list == nil then
			list = {}
			routes[p] = list
			clearKept(routeKey(p)) -- tuyến mới: xoá dấu của tuyến trước
		end
		local point = groundUnder(p, root)
		local previous = list[#list]
		table.insert(list, point)
		keepDrawing(routeKey(p), function()
			drawSphere(point, 0.8, ROUTE_COLOR, 0)
			if previous then
				drawLine(previous, point, ROUTE_COLOR, 0)
			end
		end)
		print(`[Route] {p.Name} điểm {#list}: ({fmt(point)})`)
	elseif action == "done" then
		local list = routes[p]
		if list == nil or #list == 0 then
			error("Chưa có điểm nào. Dùng /debug route add để đánh dấu")
		end
		local name = routeName or "TuyenMoi"
		local lines = { `[Route] Tuyến {name} · khu {zone or "?"} · {#list} điểm (do {p.Name} đi):` }
		for i, point in list do
			table.insert(lines, `  Order {i}: ({fmt(point)})`)
		end
		if #list >= 2 then
			-- Quái đi vòng: từ điểm cuối quay về điểm đầu
			keepDrawing(routeKey(p), function()
				drawLine(list[#list], list[1], ROUTE_COLOR, 0)
			end)
		end
		print(table.concat(lines, "\n"))
		routes[p] = nil -- lần add sau là tuyến mới
	else
		error("Cách dùng: /debug route add | /debug route done [tên tuyến] [khu]")
	end
end

local function sortedKeys(t: { [string]: boolean }): { string }
	local keys: { string } = {}
	for key in t do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

-- /debug draw [nhóm|all] [on|off]
local function drawCommand(p: Player, ...: string)
	local group, state = ...
	if group == "trail" then
		trailCommand(p, select(2, ...))
		return
	end
	if group == nil then
		local all: { [string]: boolean } = table.clone(seen)
		for g in enabled do
			all[g] = true
		end
		local on: { string } = {}
		local off: { string } = {}
		for _, g in sortedKeys(all) do
			table.insert(if enabled[g] then on else off, g)
		end
		print(`[DebugDraw] Đang bật: {table.concat(on, ", ")}. Đang tắt: {table.concat(off, ", ")}`)
		return
	end

	if state ~= "on" and state ~= "off" then
		error("Cách dùng: /debug draw <nhóm|all> on|off")
	end

	if group == "all" then
		if state == "on" then
			for g in seen do
				enabled[g] = true
			end
		else
			table.clear(enabled)
			clearShapes()
		end
	else
		enabled[group] = if state == "on" then true else nil
	end
	print(`[DebugDraw] {group}: {state}`)
end

-- /debug drawtest: vẽ thử 4 loại hình trước mặt người gõ, không cần bật nhóm nào
local function drawTestCommand(p: Player)
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		error("Chưa có nhân vật để vẽ thử")
	end
	local cf = root.CFrame
	drawLine(cf.Position, (cf * CFrame.new(0, 0, -20)).Position, Color3.new(1, 1, 0), TEST_SECONDS)
	drawSphere((cf * CFrame.new(-6, 0, -12)).Position, 3, Color3.new(0, 1, 0), TEST_SECONDS)
	drawBox(cf * CFrame.new(6, 0, -12), Vector3.new(4, 4, 4), Color3.new(0, 0.6, 1), TEST_SECONDS)
	drawCone(cf.Position + Vector3.new(0, 2, 0), cf.LookVector, 60, 15, Color3.new(1, 0, 0), TEST_SECONDS)
	print(`[DebugDraw] Đã vẽ thử trước mặt {p.Name} trong {TEST_SECONDS} giây`)
end

function DebugDraw.Init(services)
	Services = services
	folder = Instance.new("Folder")
	folder.Name = "DebugDraw"
	folder.Parent = workspace
end

function DebugDraw.Start()
	Services.DebugService.Register("draw", drawCommand)
	Services.DebugService.Register("drawtest", drawTestCommand)
	Services.DebugService.Register("route", routeCommand)
	Players.PlayerRemoving:Connect(function(p)
		stopTrail(p)
		routes[p] = nil
	end)
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed >= TRAIL_TICK and next(trails) then
			elapsed = 0
			stepTrails()
		end
	end)
end

-- API công khai (docs/contracts.md)

function DebugDraw.IsOn(group: string): boolean
	return enabled[group] == true
end

function DebugDraw.Sphere(group: string, pos: Vector3, radius: number, color: Color3?, seconds: number?)
	if shouldDraw(group) then
		drawSphere(pos, radius, color or DEFAULT_COLOR, seconds or DEFAULT_SECONDS)
	end
end

function DebugDraw.Line(group: string, from: Vector3, to: Vector3, color: Color3?, seconds: number?)
	if shouldDraw(group) then
		drawLine(from, to, color or DEFAULT_COLOR, seconds or DEFAULT_SECONDS)
	end
end

function DebugDraw.Box(group: string, cframe: CFrame, size: Vector3, color: Color3?, seconds: number?)
	if shouldDraw(group) then
		drawBox(cframe, size, color or DEFAULT_COLOR, seconds or DEFAULT_SECONDS)
	end
end

function DebugDraw.Cone(
	group: string,
	origin: Vector3,
	direction: Vector3,
	angle: number,
	range: number,
	color: Color3?,
	seconds: number?
)
	if shouldDraw(group) then
		drawCone(origin, direction, angle, range, color or DEFAULT_COLOR, seconds or DEFAULT_SECONDS)
	end
end

return DebugDraw
