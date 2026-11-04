--!strict
-- Tools/FixHidingSpots: chuyển chỗ trốn trên map sang World Contract mới (mục "Dựng chỗ trốn").
-- Chạy trong Command Bar của Studio (chế độ Edit, map chung đang mở):
--      require(game.ServerScriptService.Tools.FixHidingSpots)()                 -- chạy thử: chỉ in, không sửa
--      require(game.ServerScriptService.Tools.FixHidingSpots)({ apply = true }) -- sửa thật; Ctrl+Z để hoàn tác
-- Làm gì:
--   - Toilet: gom bồn cầu + cửa buồng gần nhất (Model có Attribute CuaBuong = true, cùng thư mục) thành
--     Model "Buong_..."; cửa đổi tên Door1, đóng lại, pivot dời ra bản lề (đầu xa tay nắm);
--     thêm HidePoint trước bồn cầu quay mặt ra cửa; chuyển tag HidingSpot, Kind, Building sang Model mới.
--   - Bed: thêm HidePoint nằm sấp dưới gầm, dọc theo chiều dài giường, đầu hướng ra phía trống.
--   - Locker: không đổi (đang chạy đúng); chỉ báo nếu thiếu Door1.
-- Chỗ nào không chắc thì bỏ qua và in [BỎ QUA] để làm tay. Xong thì chạy WorldCheck và Play thử.
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local CollectionService = game:GetService("CollectionService")
local Selection = game:GetService("Selection")

local ROOT_HEIGHT = 3 -- HumanoidRootPart cách sàn khi đứng (R15 mặc định)
local PRONE_HEIGHT = 0.7 -- HumanoidRootPart cách sàn khi nằm sấp
local BODY_TO_HEAD = 2.6 -- từ HumanoidRootPart tới đỉnh đầu
local INSIDE_DOOR = 0.9 -- HidePoint lùi vào trong so với cửa buồng
local MIN_CLEARANCE = 1.2 -- gầm giường thấp hơn mức này thì cảnh báo

type Options = { apply: boolean? }
type Candidate = { door: Model, hinge: Vector3, open: Vector3, width: number, gap: number }

local function horizontal(v: Vector3): Vector3
	local flat = Vector3.new(v.X, 0, v.Z)
	return if flat.Magnitude > 1e-4 then flat.Unit else Vector3.zero
end

local function short(instance: Instance): string
	return (instance:GetFullName():gsub("^Workspace%.", ""))
end

local function excludeParams(list: { Instance }): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = list
	return params
end

-- Khoảng trống theo một hướng (tối đa `range`)
local function freeDistance(origin: Vector3, dir: Vector3, range: number, params: RaycastParams): number
	local hit = workspace:Raycast(origin, dir * range, params)
	return if hit then (hit.Position - origin).Magnitude else range
end

local function floorBelow(pos: Vector3, params: RaycastParams): number?
	local hit = workspace:Raycast(pos + Vector3.new(0, 1, 0), Vector3.new(0, -30, 0), params)
	return if hit then hit.Position.Y else nil
end

local function newHidePoint(cframe: CFrame): Part
	local part = Instance.new("Part")
	part.Name = "HidePoint"
	part.Size = Vector3.new(1, 1, 1)
	part.Anchored = true
	part.Transparency = 1
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CFrame = cframe
	return part
end

-- Cánh cửa (BasePart lớn nhất) và tay nắm (BasePart còn lại gần nhất) của một Model cửa
local function leafOf(door: Model): (BasePart?, BasePart?)
	local parts: { BasePart } = {}
	for _, d in door:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
		end
	end
	table.sort(parts, function(a, b)
		return a.Size.X * a.Size.Y * a.Size.Z > b.Size.X * b.Size.Y * b.Size.Z
	end)
	return parts[1], parts[2]
end

-- Bản lề (đầu cánh xa tay nắm), hướng bản lề → đầu kia, bề rộng cánh
local function hingeOf(door: Model): (Vector3?, Vector3?, number)
	local leaf, handle = leafOf(door)
	if leaf == nil or handle == nil then
		return nil, nil, 0
	end
	local wide = leaf.Size.X >= leaf.Size.Z
	local axis = horizontal(if wide then leaf.CFrame.RightVector else leaf.CFrame.LookVector)
	local width = if wide then leaf.Size.X else leaf.Size.Z
	local a = leaf.Position + axis * width / 2
	local b = leaf.Position - axis * width / 2
	local hp = handle.Position
	if (Vector3.new(a.X, 0, a.Z) - Vector3.new(hp.X, 0, hp.Z)).Magnitude >= (Vector3.new(b.X, 0, b.Z) - Vector3.new(hp.X, 0, hp.Z)).Magnitude then
		return a, -axis, width
	end
	return b, axis, width
end

local function setPivot(instance: PVInstance, pivot: CFrame)
	if instance:IsA("Model") then
		local pp = instance.PrimaryPart
		if pp then
			pp.PivotOffset = pp.CFrame:ToObjectSpace(pivot)
		else
			instance.WorldPivot = pivot
		end
	elseif instance:IsA("BasePart") then
		instance.PivotOffset = instance.CFrame:ToObjectSpace(pivot)
	end
end

return function(options: Options?)
	local apply = options ~= nil and options.apply == true
	local log: { string } = {}
	local touched: { Instance } = {}
	local counts = { done = 0, skipped = 0, ok = 0 }

	local function say(text: string)
		table.insert(log, text)
	end

	local recording: string? = nil
	if apply then
		recording = ChangeHistoryService:TryBeginRecording("FixHidingSpots")
	end

	local usedDoors: { [Instance]: boolean } = {}

	-- Buồng vệ sinh
	local function fixToilet(spot: Model)
		local where = short(spot)
		if spot:FindFirstChild("Door1") then
			counts.ok += 1
			say(`[ĐÃ ĐÚNG] {where}: đã có Door1`)
			return
		end
		local parent = spot.Parent
		if parent == nil then
			return
		end
		local tCf, tSize = spot:GetBoundingBox()
		local T = tCf.Position
		local floorY = T.Y - tSize.Y / 2 -- bồn cầu đặt trên sàn

		local doors: { Model } = {}
		for _, child in parent:GetChildren() do
			if child:IsA("Model") and child ~= spot and not usedDoors[child]
				and (child:GetAttribute("CuaBuong") == true or string.find(child.Name, "CuaBuong") ~= nil) then
				table.insert(doors, child)
			end
		end

		-- Cửa của buồng: cánh cửa gần bồn cầu nhất (không dùng raycast: dải ốp tường, Union... chặn tia sai)
		local options: { Candidate } = {}
		for _, door in doors do
			local leaf = leafOf(door)
			local hinge, openDir, width = hingeOf(door)
			if leaf and hinge and openDir then
				local gap = Vector3.new(leaf.Position.X - T.X, 0, leaf.Position.Z - T.Z).Magnitude
				table.insert(options, { door = door, hinge = hinge, open = openDir, width = width, gap = gap })
			end
		end
		table.sort(options, function(a, b)
			return a.gap < b.gap
		end)
		local pick = options[1]
		local second = options[2]
		if pick == nil then
			counts.skipped += 1
			say(`[BỎ QUA] {where}: không tìm thấy cửa buồng (Model có Attribute CuaBuong = true, có cánh và tay nắm) cùng thư mục`)
			return
		end
		if pick.gap > 10 or (second and second.gap - pick.gap < 0.5) then
			counts.skipped += 1
			say(`[BỎ QUA] {where}: không chắc cửa nào thuộc buồng này (gần nhất {pick.door.Name} {string.format("%.1f", pick.gap)} stud), làm tay`)
			return
		end

		-- Thế đóng: cánh đi qua bản lề, tâm cánh nằm thẳng trước bồn cầu (bồn cầu ở giữa buồng).
		-- Có 2 nghiệm đối xứng; lấy nghiệm gần thế cửa đang mở nhất.
		local flatT = Vector3.new(T.X, pick.hinge.Y, T.Z)
		local toToilet = flatT - pick.hinge
		local half = pick.width / 2
		if toToilet.Magnitude <= half then
			counts.skipped += 1
			say(`[BỎ QUA] {where}: bản lề {pick.door.Name} quá sát bồn cầu, làm tay`)
			return
		end
		local phi = math.acos(half / toToilet.Magnitude)
		local base = math.atan2(toToilet.Z, toToilet.X)
		local d1 = Vector3.new(math.cos(base + phi), 0, math.sin(base + phi))
		local d2 = Vector3.new(math.cos(base - phi), 0, math.sin(base - phi))
		local dir = if d1:Dot(pick.open) >= d2:Dot(pick.open) then d1 else d2
		local turn = math.deg(math.acos(math.clamp(dir:Dot(pick.open), -1, 1)))
		if turn > 120 then
			counts.skipped += 1
			say(`[BỎ QUA] {where}: phải xoay cửa {math.floor(turn)}° mới đóng được, nghi sai, làm tay`)
			return
		end
		usedDoors[pick.door] = true
		local mid = pick.hinge + dir * half
		local f = horizontal(Vector3.yAxis:Cross(dir)) -- hướng ra ngoài buồng
		if f:Dot(mid - flatT) < 0 then
			f = -f
		end

		local up = Vector3.yAxis
		local openPivot = CFrame.fromMatrix(pick.hinge, pick.open, up) -- X: bản lề → đầu cánh, như cửa đang đứng
		local closedPivot = CFrame.fromMatrix(pick.hinge, dir, up) -- X: bản lề → đầu cánh khi đóng
		local hidePos = Vector3.new(mid.X, floorY + ROOT_HEIGHT, mid.Z) - f * INSIDE_DOOR
		local name = "Buong_" .. (string.match(spot.Name, "^BonCau_(.+)$") or spot.Name)
		local tagged = CollectionService:HasTag(pick.door, "Door")

		say(`[SỬA] {where}: + {pick.door.Name} → {name} (đóng cửa: xoay {math.floor(turn)}°{if tagged then ", gỡ tag Door" else ""})`)
		counts.done += 1
		if not apply then
			return
		end

		local model = Instance.new("Model")
		model.Name = name
		local hidePoint = newHidePoint(CFrame.lookAt(hidePos, hidePos + f))
		hidePoint.Parent = model
		model.PrimaryPart = hidePoint

		local door = pick.door
		setPivot(door, openPivot)
		door:PivotTo(closedPivot) -- đóng cửa; pivot giữ ở bản lề
		door:SetAttribute("TenGoc", door.Name)
		door.Name = "Door1"
		if tagged then
			CollectionService:RemoveTag(door, "Door")
		end
		door.Parent = model

		for _, attr in { "Kind", "Building" } do
			model:SetAttribute(attr, spot:GetAttribute(attr))
			spot:SetAttribute(attr, nil)
		end
		CollectionService:RemoveTag(spot, "HidingSpot")
		spot.Parent = model
		model.Parent = parent
		CollectionService:AddTag(model, "HidingSpot")
		table.insert(touched, model)
	end

	-- Giường
	local function fixBed(spot: Model)
		local where = short(spot)
		local pp = spot.PrimaryPart
		if spot:FindFirstChild("HidePoint") then
			counts.ok += 1
			say(`[ĐÃ ĐÚNG] {where}: đã có HidePoint`)
			return
		end
		if pp == nil then
			counts.skipped += 1
			say(`[BỎ QUA] {where}: chưa có PrimaryPart`)
			return
		end
		local cf = pp.CFrame
		local right, look = horizontal(cf.RightVector), horizontal(cf.LookVector)
		local longAxis, longHalf, shortAxis, shortHalf
		if pp.Size.X >= pp.Size.Z then
			longAxis, longHalf, shortAxis, shortHalf = right, pp.Size.X / 2, look, pp.Size.Z / 2
		else
			longAxis, longHalf, shortAxis, shortHalf = look, pp.Size.Z / 2, right, pp.Size.X / 2
		end
		local params = excludeParams({ spot })
		local floorY = floorBelow(cf.Position, params)
		if floorY == nil then
			counts.skipped += 1
			say(`[BỎ QUA] {where}: không tìm thấy sàn dưới giường`)
			return
		end
		local low = Vector3.new(cf.Position.X, floorY + 0.5, cf.Position.Z)

		-- Phía trống: bên dài nào và đầu nào có khoảng trống xa hơn
		local function sideFree(axis: Vector3, half: number): number
			return freeDistance(low + axis * (half + 0.1), axis, 20, params)
		end
		local side = if sideFree(shortAxis, shortHalf) >= sideFree(-shortAxis, shortHalf) then shortAxis else -shortAxis
		local head = if sideFree(longAxis, longHalf) >= sideFree(-longAxis, longHalf) then longAxis else -longAxis

		local pos = cf.Position + head * math.max(0, longHalf - BODY_TO_HEAD) + side * math.max(0, shortHalf - 0.9)
		pos = Vector3.new(pos.X, floorY + PRONE_HEIGHT, pos.Z)

		-- Gầm giường: tia từ sàn lên chạm mặt dưới giường
		local include = RaycastParams.new()
		include.FilterType = Enum.RaycastFilterType.Include
		include.FilterDescendantsInstances = { spot }
		local hit = workspace:Raycast(Vector3.new(pos.X, floorY + 0.05, pos.Z), Vector3.new(0, 10, 0), include)
		local clearance = if hit then hit.Position.Y - floorY else nil
		local note = if clearance == nil then "không đo được gầm"
			elseif clearance < MIN_CLEARANCE then `gầm chỉ {string.format("%.1f", clearance)} stud, nhân vật có thể lọt vào giường`
			else `gầm {string.format("%.1f", clearance)} stud`

		say(`[SỬA] {where}: thêm HidePoint nằm sấp ({note}); Play thử rồi chỉnh góc nếu cần`)
		counts.done += 1
		if not apply then
			return
		end
		-- Nằm sấp: đỉnh đầu (UpVector) hướng `head`, mặt (LookVector) úp xuống sàn
		local back = Vector3.yAxis
		local hidePoint = newHidePoint(CFrame.fromMatrix(pos, head:Cross(back), head, back))
		hidePoint.Parent = spot
		spot.PrimaryPart = hidePoint
		table.insert(touched, hidePoint)
	end

	for _, spot in CollectionService:GetTagged("HidingSpot") do
		if not spot:IsA("Model") or not spot:IsDescendantOf(workspace) then
			continue
		end
		local kind = spot:GetAttribute("Kind")
		if kind == "Toilet" then
			fixToilet(spot)
		elseif kind == "Bed" then
			fixBed(spot)
		elseif kind == "Locker" then
			if spot:FindFirstChild("Door1") then
				counts.ok += 1
			else
				counts.skipped += 1
				say(`[BỎ QUA] {short(spot)}: tủ chưa có Door1, làm tay`)
			end
		end
	end

	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	table.sort(log)
	for _, line in log do
		print(line)
	end
	print(
		`[FixHidingSpots] {if apply then "ĐÃ SỬA" else "CHẠY THỬ"}: {counts.done} chỗ cần sửa, {counts.skipped} bỏ qua, {counts.ok} đã đúng.`
			.. (if apply then " Ctrl+Z để hoàn tác. Tiếp theo: chạy WorldCheck rồi Play thử." else ' Sửa thật: thêm ({ apply = true }).')
	)
	if apply and #touched > 0 then
		Selection:Set(touched)
	end
end
