--!strict
-- Tools/ExportMinimap: dựng lại Controllers/Presentation/Minimap/MapData.lua từ map đang mở (không phải code gameplay).
-- Đọc trên map:
--   - Khối tag Building (BuildingId): hộp từng toà. Một toà nhiều khối thì gộp. Khối xoay thì lấy hộp bao theo X, Z.
--   - Toà không có khối Building nhưng có TaskNode ghi Building (sân, bãi ngoài trời): hộp bao các node, nới OUTDOOR_PAD.
--   - Khối tag SafeZone (SafeZoneId): khu an toàn.
--   - EventStation có Event = "PowerFix": trạm điện (chỉ hiện trên sơ đồ khi mất điện).
--   - Khung ảnh nền (vùng world mà ảnh sơ đồ phủ), một trong ba cách, ưu tiên từ trên xuống:
--       1. options.frame = { minX, minZ, width, height } nếu bạn biết sẵn vùng đã chụp.
--       2. Hai Part (hoặc hơn) gắn tag "MapAnchor", mỗi Part có Attribute Px, Py = toạ độ pixel của đúng điểm đó
--          trên ảnh sơ đồ. Đặt ở chỗ dễ nhận trên ảnh, cách xa nhau (vd góc toà ở góc trên trái và góc dưới phải).
--       3. Không có gì: lấy hộp bao mọi thứ ở trên + FRAME_PAD và cảnh báo. Ảnh phải phủ đúng vùng này mới khớp.
-- Ảnh sơ đồ: Bắc ở trên, X tăng sang phải, Z tăng xuống dưới (camera chụp từ trên xuống, không xoay).
-- Cách dùng (Command Bar trong Studio, chế độ Edit, map đang mở):
--      require(game.ServerScriptService.Tools.ExportMinimap)()                                   -- ảnh 1024×670
--      require(game.ServerScriptService.Tools.ExportMinimap)({ image = Vector2.new(1024, 670) })
--      require(game.ServerScriptService.Tools.ExportMinimap)({ frame = { minX = -800, minZ = -500, width = 1600, height = 1047 } })
-- Kết quả: ModuleScript ServerStorage.MapData_Export (được chọn sẵn). Mở nó, chép hết nội dung đè vào
-- src/client/Controllers/Presentation/Minimap/MapData.lua trong VS Code rồi lưu. Không sửa gì trên map.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Selection = game:GetService("Selection")
local ServerStorage = game:GetService("ServerStorage")

local OUTDOOR_PAD = 10 -- stud: nới hộp bao TaskNode của toà ngoài trời
local FRAME_PAD = 40 -- stud: lề khung khi không có MapAnchor
local ASPECT_WARN = 0.03 -- tỉ lệ stud/px theo X và Z lệch quá 3% thì cảnh báo ảnh bị kéo giãn

type Options = { image: Vector2?, frame: { minX: number, minZ: number, width: number, height: number }? }
type Box = { x0: number, z0: number, x1: number, z1: number }

local function boxOf(instance: Instance): Box?
	local cf = CFrame.identity
	local size = Vector3.zero
	if instance:IsA("BasePart") then
		cf, size = instance.CFrame, instance.Size
	elseif instance:IsA("Model") then
		cf, size = instance:GetBoundingBox()
	else
		return nil
	end
	local h = size / 2
	local box: Box = { x0 = math.huge, z0 = math.huge, x1 = -math.huge, z1 = -math.huge }
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local p = cf:PointToWorldSpace(Vector3.new(sx * h.X, 0, sz * h.Z))
			box.x0, box.x1 = math.min(box.x0, p.X), math.max(box.x1, p.X)
			box.z0, box.z1 = math.min(box.z0, p.Z), math.max(box.z1, p.Z)
		end
	end
	return box
end

local function merge(a: Box?, b: Box): Box
	if a == nil then
		return { x0 = b.x0, z0 = b.z0, x1 = b.x1, z1 = b.z1 }
	end
	return { x0 = math.min(a.x0, b.x0), z0 = math.min(a.z0, b.z0), x1 = math.max(a.x1, b.x1), z1 = math.max(a.z1, b.z1) }
end

local function n(v: number): string
	local r = math.floor(v * 10 + 0.5) / 10
	return if r == math.floor(r) then string.format("%d", r) else string.format("%.1f", r)
end

local function rect(b: Box): string
	return `\{ x = {n(b.x0)}, z = {n(b.z0)}, w = {n(b.x1 - b.x0)}, h = {n(b.z1 - b.z0)} }`
end

-- Khung theo các MapAnchor: bình phương tối thiểu riêng từng trục, world = gốc + px × tỉ lệ
local function frameFromAnchors(image: Vector2): ({ minX: number, minZ: number, width: number, height: number }?, string?)
	local pts = {}
	for _, a in CollectionService:GetTagged("MapAnchor") do
		local px, py = a:GetAttribute("Px"), a:GetAttribute("Py")
		local pos = if a:IsA("BasePart") then a.Position elseif a:IsA("Model") then a:GetPivot().Position else nil
		if type(px) == "number" and type(py) == "number" and pos then
			table.insert(pts, { px = px, py = py, x = pos.X, z = pos.Z })
		end
	end
	if #pts < 2 then
		return nil, if #pts == 1 then "chỉ có 1 MapAnchor, cần ít nhất 2" else nil
	end
	local function fit(get: (any) -> (number, number)): (number?, number?)
		local sp, sw, spp, spw, k = 0, 0, 0, 0, #pts
		for _, p in pts do
			local u, w = get(p)
			sp += u
			sw += w
			spp += u * u
			spw += u * w
		end
		local d = k * spp - sp * sp
		if math.abs(d) < 1e-6 then
			return nil, nil
		end
		local scale = (k * spw - sp * sw) / d
		return (sw - scale * sp) / k, scale
	end
	local x0, sx = fit(function(p)
		return p.px, p.x
	end)
	local z0, sz = fit(function(p)
		return p.py, p.z
	end)
	if x0 == nil or z0 == nil or sx == nil or sz == nil then
		return nil, "các MapAnchor phải khác nhau cả Px lẫn Py"
	end
	if sx <= 0 or sz <= 0 then
		return nil, "ảnh bị lật hoặc xoay so với world (cần Bắc ở trên, X sang phải, Z xuống dưới)"
	end
	if math.abs(sx - sz) / math.max(sx, sz) > ASPECT_WARN then
		warn(`[ExportMinimap] Tỉ lệ X {string.format("%.3f", sx)} và Z {string.format("%.3f", sz)} stud/px lệch nhau: ảnh bị kéo giãn hoặc Px/Py chưa chuẩn`)
	end
	return { minX = x0, minZ = z0, width = image.X * sx, height = image.Y * sz }, nil
end

return function(options: Options?)
	local opts: Options = options or {}
	local image = opts.image or Vector2.new(1024, 670)

	local names: { [string]: string } = {}
	local ok, defs = pcall(function()
		return (require(ReplicatedStorage.Shared.Defs) :: any).Buildings
	end)
	if ok and type(defs) == "table" then
		for id, name in defs do
			names[tostring(id)] = tostring(name)
		end
	end

	-- Toà
	local buildings: { [string]: Box } = {}
	local source: { [string]: string } = {}
	for _, part in CollectionService:GetTagged("Building") do
		local id = part:GetAttribute("BuildingId")
		local b = boxOf(part)
		if typeof(id) == "string" and id ~= "" and b then
			buildings[id] = merge(buildings[id], b)
			source[id] = "khối Building"
		end
	end
	local outdoor: { [string]: Box } = {}
	for _, node in CollectionService:GetTagged("TaskNode") do
		local id = node:GetAttribute("Building")
		local b = boxOf(node)
		if typeof(id) == "string" and id ~= "" and buildings[id] == nil and b then
			outdoor[id] = merge(outdoor[id], b)
		end
	end
	for id, b in outdoor do
		buildings[id] = { x0 = b.x0 - OUTDOOR_PAD, z0 = b.z0 - OUTDOOR_PAD, x1 = b.x1 + OUTDOOR_PAD, z1 = b.z1 + OUTDOOR_PAD }
		source[id] = "hộp bao TaskNode (ngoài trời)"
	end

	-- Khu an toàn
	local safe: { { id: string, box: Box } } = {}
	for _, part in CollectionService:GetTagged("SafeZone") do
		local b = boxOf(part)
		if b then
			table.insert(safe, { id = tostring(part:GetAttribute("SafeZoneId") or part.Name), box = b })
		end
	end
	table.sort(safe, function(a, b)
		return a.id < b.id
	end)

	-- Trạm điện
	local stations: { { id: string, x: number, z: number } } = {}
	for _, st in CollectionService:GetTagged("EventStation") do
		if st:GetAttribute("Event") == "PowerFix" then
			local b = boxOf(st)
			if b then
				local id = st:GetAttribute("Building") or st:GetAttribute("Role") or st.Name
				table.insert(stations, { id = tostring(id), x = (b.x0 + b.x1) / 2, z = (b.z0 + b.z1) / 2 })
			end
		end
	end
	table.sort(stations, function(a, b)
		return a.id < b.id
	end)

	-- Khung ảnh nền
	local frame = opts.frame
	local frameNote: string
	if frame then
		frameNote = "nhập tay (options.frame)"
	else
		local f, err = frameFromAnchors(image)
		if err then
			warn(`[ExportMinimap] MapAnchor: {err}`)
		end
		if f then
			frame = f
			frameNote = "tính từ các Part tag MapAnchor (Px, Py)"
		else
			local all: Box? = nil
			for _, b in buildings do
				all = merge(all, b)
			end
			for _, s in safe do
				all = merge(all, s.box)
			end
			if all == nil then
				error("[ExportMinimap] Map không có khối Building / SafeZone nào")
			end
			frame = {
				minX = all.x0 - FRAME_PAD,
				minZ = all.z0 - FRAME_PAD,
				width = all.x1 - all.x0 + FRAME_PAD * 2,
				height = all.z1 - all.z0 + FRAME_PAD * 2,
			}
			frameNote = "TẠM: hộp bao các toà, chưa chắc khớp ảnh (thêm MapAnchor để khớp)"
			warn("[ExportMinimap] Chưa có MapAnchor: khung lấy theo hộp bao các toà, ảnh sơ đồ phải phủ đúng vùng này")
		end
	end
	assert(frame)

	-- Ghi file
	local ids = {}
	for id in buildings do
		table.insert(ids, id)
	end
	table.sort(ids)
	local L = {}
	local function line(s: string)
		table.insert(L, s)
	end
	line("--!strict")
	line("-- Controllers/Presentation/Minimap/MapData (cụm K7 Trình bày, phía client)")
	line(`-- Tự sinh bởi Tools/ExportMinimap ({os.date("%d/%m/%Y %H:%M")}) từ place "{game.Name}". Sửa map thì chạy lại tool.`)
	line("-- Trục ngang = world X, trục dọc = world Z (Bắc ở trên). Ảnh nền kéo phủ đúng Frame.")
	line("")
	line("export type Rect = { x: number, z: number, w: number, h: number }")
	line("")
	line("local MapData = {}")
	line("")
	line(`-- Vùng world ảnh sơ đồ phủ (ảnh {image.X}×{image.Y} px): {frameNote}`)
	line(`MapData.Frame = \{ minX = {n(frame.minX)}, minZ = {n(frame.minZ)}, width = {n(frame.width)}, height = {n(frame.height)} }`)
	line("")
	line("-- Hộp của từng toà / điểm (góc trên trái theo world X, Z)")
	line("MapData.Buildings = {")
	for _, id in ids do
		local name = names[id]
		line(`\t["{id}"] = {rect(buildings[id])}, -- {if name then name .. " · " else ""}{source[id]}`)
	end
	line("} :: { [string]: Rect }")
	line("")
	line("-- Khu an toàn (SafeZone)")
	line("MapData.SafeZones = {")
	for _, s in safe do
		line(`\t{rect(s.box)}, -- {s.id}`)
	end
	line("} :: { Rect }")
	line("")
	line("-- Trạm điện (EventStation PowerFix): chỉ hiện trên sơ đồ khi mất điện")
	line("MapData.PowerStations = {")
	for _, s in stations do
		line(`\t\{ id = "{s.id}", x = {n(s.x)}, z = {n(s.z)} },`)
	end
	line("} :: { { id: string, x: number, z: number } }")
	line("")
	line("return table.freeze(MapData)")

	local old = ServerStorage:FindFirstChild("MapData_Export")
	if old then
		old:Destroy()
	end
	local module = Instance.new("ModuleScript")
	module.Name = "MapData_Export"
	module.Source = table.concat(L, "\n") .. "\n"
	module.Parent = ServerStorage
	Selection:Set({ module })

	print(`[ExportMinimap] {#ids} toà, {#safe} khu an toàn, {#stations} trạm điện. Khung: {frameNote}`)
	print(`[ExportMinimap]   Frame minX {n(frame.minX)}, minZ {n(frame.minZ)}, rộng {n(frame.width)}, cao {n(frame.height)} stud`)
	for id in buildings do
		if names[id] == nil and source[id] ~= "khối Building" then
			print(`[ExportMinimap]   toà {id}: {source[id]}`)
		end
	end
	if #stations == 0 then
		warn("[ExportMinimap] Không thấy EventStation Event = \"PowerFix\": sơ đồ sẽ không hiện trạm điện")
	end
	print("[ExportMinimap] Xong: mở ServerStorage.MapData_Export, chép đè vào Minimap/MapData.lua")
end
