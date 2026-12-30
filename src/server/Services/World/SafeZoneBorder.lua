--!strict
-- Services/World/SafeZoneBorder (cụm K2 Thế giới)
-- Viền xanh mờ, thấp ngang bàn chân, chạy quanh mỗi khu an toàn (part tag SafeZone trong workspace) để người chơi
-- biết quái không vào được tới đâu. Viền bám theo mặt đất, kể cả chỗ dốc.
-- Chỉ là hình ảnh: không va chạm, không chặn raycast, không đổi luật an toàn (WorldService.IsSafe).
-- Dựng ở server vì server luôn có đủ map; client bật StreamingEnabled nên có lúc chưa có mặt đất để dò độ cao.
local CollectionService = game:GetService("CollectionService")

local SafeZoneBorder = {}

local TAG = "SafeZone"

-- Thông số hình ảnh, không phải số cân bằng game
local LOOK = {
	Color = Color3.fromRGB(60, 220, 110),
	Transparency = 0.93, -- càng gần 1 càng nhạt; Neon trong đêm rất sáng nên phải để cao
	Height = 1, -- stud tính từ mặt đất, ngang bàn chân nhân vật
	Sink = 0.2, -- chôn xuống đất bấy nhiêu stud để không hở chân viền
	Thickness = 0.1,
	SampleStep = 2, -- dò độ cao mặt đất mỗi bấy nhiêu stud
	StraightTolerance = 0.05, -- mặt đất lệch đường thẳng không quá mức này thì gộp chung một đoạn
	FloorAboveTerrain = 2, -- sàn, bậc thềm cao hơn Terrain không quá mức này thì viền nằm trên sàn
}

local folder: Folder? = nil
local rebuildPending = false

-- Độ cao mặt đất tại (x, z). Dò Terrain trước rồi tìm sàn ngay trên nó, nên không bắt nhầm mái nhà.
local function groundAt(x: number, z: number, top: number, bottom: number): number?
	local terrainOnly = RaycastParams.new()
	terrainOnly.FilterType = Enum.RaycastFilterType.Include
	terrainOnly.FilterDescendantsInstances = { workspace.Terrain }
	terrainOnly.IgnoreWater = true
	local terrainHit = workspace:Raycast(Vector3.new(x, top, z), Vector3.new(0, bottom - top, 0), terrainOnly)
	if terrainHit == nil then
		return nil
	end

	local terrainY = terrainHit.Position.Y
	local params = RaycastParams.new()
	params.RespectCanCollide = true
	params.IgnoreWater = true
	local ignored: { Instance } = {}
	local from = Vector3.new(x, terrainY + LOOK.FloorAboveTerrain, z)
	while true do
		params.FilterDescendantsInstances = ignored
		local hit = workspace:Raycast(from, Vector3.new(0, -LOOK.FloorAboveTerrain - 1, 0), params)
		if hit == nil then
			return terrainY
		end
		local part = hit.Instance
		if part:IsA("Terrain") or (part :: BasePart).Anchored then
			return hit.Position.Y
		end
		table.insert(ignored, part) -- nhân vật, đồ vật đang đứng đó
	end
end

local function addSegment(from: Vector3, to: Vector3, parent: Instance)
	local lift = Vector3.new(0, (LOOK.Height - LOOK.Sink) / 2, 0)
	local part = Instance.new("Part")
	part.Name = "Segment"
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon -- vẫn thấy được trong đêm
	part.Color = LOOK.Color
	part.Transparency = LOOK.Transparency
	part.Size = Vector3.new(LOOK.Thickness, LOOK.Height + LOOK.Sink, (to - from).Magnitude)
	part.CFrame = CFrame.lookAt((from + to) / 2 + lift, to + lift)
	part.Parent = parent
end

-- Dựng một cạnh từ from tới to (hai góc của khu, chỉ dùng X và Z)
local function addEdge(from: Vector3, to: Vector3, top: number, bottom: number, parent: Instance)
	local count = math.max(1, math.ceil((to - from).Magnitude / LOOK.SampleStep))
	local raw: { number? } = {}
	for i = 0, count do
		local at = from:Lerp(to, i / count)
		raw[i + 1] = groundAt(at.X, at.Z, top, bottom)
	end

	-- Lấy số giữa của ba điểm liền nhau: bỏ qua vật nhỏ nhô lên (cọc rào) mà vẫn giữ bậc thềm
	local points: { Vector3? } = {}
	for i = 0, count do
		local y = raw[i + 1]
		local before, after = raw[i], raw[i + 2]
		if y and before and after then
			y = math.max(math.min(before, y), math.min(math.max(before, y), after))
		end
		local at = from:Lerp(to, i / count)
		points[i + 1] = if y then Vector3.new(at.X, y, at.Z) else nil
	end

	-- Gộp các điểm thẳng hàng thành một đoạn cho ít part
	local first = 1
	while first <= count do
		local a, b = points[first], points[first + 1]
		if a == nil or b == nil then
			first += 1 -- không có mặt đất ở đây
			continue
		end
		local last = first + 1
		while last <= count do
			local candidate = points[last + 1]
			if candidate == nil then
				break
			end
			local straight = true
			for k = first + 1, last do
				local p = points[k] :: Vector3
				local expected = a.Y + (candidate.Y - a.Y) * (k - first) / (last + 1 - first)
				if math.abs(p.Y - expected) > LOOK.StraightTolerance then
					straight = false
					break
				end
			end
			if not straight then
				break
			end
			b = candidate
			last += 1
		end
		addSegment(a, b :: Vector3, parent)
		first = last
	end
end

local function addZone(zone: BasePart, parent: Instance)
	local id = zone:GetAttribute("SafeZoneId")
	local half = zone.Size / 2
	local top, bottom = zone.Position.Y + half.Y, zone.Position.Y - half.Y - 10

	local model = Instance.new("Model")
	model.Name = `Border{id or ""}`
	local corners = {
		zone.CFrame * Vector3.new(-half.X, 0, -half.Z),
		zone.CFrame * Vector3.new(half.X, 0, -half.Z),
		zone.CFrame * Vector3.new(half.X, 0, half.Z),
		zone.CFrame * Vector3.new(-half.X, 0, half.Z),
	}
	for i, corner in corners do
		addEdge(corner, corners[i % 4 + 1], top, bottom, model)
	end
	model.Parent = parent
end

local function rebuild()
	if folder then
		folder:Destroy()
	end
	local new = Instance.new("Folder")
	new.Name = "SafeZoneBorders"
	for _, zone in CollectionService:GetTagged(TAG) do
		-- Bản sao lưu map trong ServerStorage cũng mang tag này
		if zone:IsA("BasePart") and zone:IsDescendantOf(workspace) then
			addZone(zone, new)
		end
	end
	new.Parent = workspace
	folder = new
end

-- Gắn hoặc gỡ nhiều tag cùng lúc chỉ dựng lại một lần, ở cuối frame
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

function SafeZoneBorder.Start()
	rebuild()
	CollectionService:GetInstanceAddedSignal(TAG):Connect(scheduleRebuild)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(scheduleRebuild)
end

return SafeZoneBorder
