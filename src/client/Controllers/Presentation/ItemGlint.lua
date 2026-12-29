--!strict
-- Controllers/Presentation/ItemGlint (cụm K7 Trình bày, phía client)
-- Đồ nằm trên đất (tag ItemPickup, ItemService gắn) thỉnh thoảng loáng lên: một vệt trắng xéo quét nhanh qua bề mặt,
--   hết lượt mới tới lượt sau. Không dùng Highlight, để không lẫn với viền vàng của task.
--   Vệt gồm LOOK.Lines đường xéo song song trên màn hình. Mỗi đường bắn các tia từ camera vào món đồ, tia nào trúng
--   thì nối Beam ở đó, nên vệt nằm sát bề mặt và không lòi ra ngoài hình món đồ.
--   Chỉ vẽ cho đồ trong LOOK.Range quanh camera; giữa hai lượt loáng thì không bắn tia.
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local ItemGlint = {}

local TAG = "ItemPickup"

-- Thông số hình ảnh, không phải số cân bằng game
local LOOK = {
	Color = Color3.new(1, 1, 1),
	SweepSeconds = 0.35, -- một lượt quét qua món đồ
	RestSeconds = 0.5, -- nghỉ giữa hai lượt
	Width = 0.3, -- vệt rộng bằng bấy nhiêu phần bề ngang món đồ
	Brightness = 1.5,
	CoreTransparency = 0.1, -- giữa vệt
	EdgeTransparency = 0.8, -- hai mép vệt
	Lift = 0.06, -- stud: nhấc khỏi bề mặt về phía camera, để góc cạnh không che mất vệt
	Lines = 9,
	Samples = 14, -- số tia trên một đường
	Range = 60, -- stud
	RefreshSeconds = 0.5, -- giây giữa hai lần tìm đồ gần camera
}

type Line = { points: { Attachment }, beams: { Beam } } -- beams[i] nối points[i] với points[i + 1]
type Glint = { box: CFrame, size: Vector3, params: RaycastParams, offset: number, shown: boolean, lines: { Line } }

local glints: { [BasePart]: Glint } = {}
local elapsed = LOOK.RefreshSeconds

local function makeLine(handle: BasePart, transparency: number): Line
	local points: { Attachment } = {}
	local beams: { Beam } = {}
	for i = 1, LOOK.Samples do
		local point = Instance.new("Attachment")
		point.Name = "ItemGlint"
		point.Parent = handle
		points[i] = point
	end
	for i = 1, LOOK.Samples - 1 do
		local beam = Instance.new("Beam")
		beam.Attachment0 = points[i]
		beam.Attachment1 = points[i + 1]
		beam.Color = ColorSequence.new(LOOK.Color)
		beam.Brightness = LOOK.Brightness
		beam.LightEmission = 1
		beam.LightInfluence = 0 -- vẫn sáng trong phòng tối
		beam.Transparency = NumberSequence.new(transparency)
		beam.FaceCamera = true
		beam.Segments = 1
		beam.Enabled = false
		beam.Parent = points[i]
		beams[i] = beam
	end
	return { points = points, beams = beams }
end

local function makeGlint(model: Model, handle: BasePart): Glint
	local box, size = model:GetBoundingBox()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { model }
	local lines: { Line } = {}
	local middle = (LOOK.Lines + 1) / 2
	for i = 1, LOOK.Lines do
		local edge = math.abs(i - middle) / (middle - 1) -- 0 = giữa vệt, 1 = mép
		lines[i] = makeLine(handle, LOOK.CoreTransparency + (LOOK.EdgeTransparency - LOOK.CoreTransparency) * edge)
	end
	-- offset ngẫu nhiên: các món cạnh nhau không loáng cùng lúc
	return { box = box, size = size, params = params, offset = math.random() * 10, shown = false, lines = lines }
end

local function removeGlint(handle: BasePart)
	for _, line in glints[handle].lines do
		for _, point in line.points do
			point:Destroy()
		end
	end
	glints[handle] = nil
end

local function refresh()
	local eye = workspace.CurrentCamera.CFrame.Position
	for handle in glints do
		if (handle.Position - eye).Magnitude > LOOK.Range then
			removeGlint(handle)
		end
	end
	for _, model in CollectionService:GetTagged(TAG) do
		local handle = if model:IsA("Model") then model.PrimaryPart else nil -- nil: chưa stream vào
		if handle and glints[handle] == nil and (handle.Position - eye).Magnitude <= LOOK.Range then
			glints[handle] = makeGlint(model :: Model, handle)
		end
	end
end

local function hide(glint: Glint)
	if not glint.shown then
		return
	end
	glint.shown = false
	for _, line in glint.lines do
		for _, beam in line.beams do
			beam.Enabled = false
		end
	end
end

-- Nửa bề rộng của khung bao khi nhìn theo hướng `dir`
local function halfExtent(glint: Glint, dir: Vector3): number
	local d = glint.box:VectorToObjectSpace(dir):Abs()
	return d:Dot(glint.size) / 2
end

local function draw(glint: Glint)
	local time = (os.clock() + glint.offset) % (LOOK.SweepSeconds + LOOK.RestSeconds)
	if time > LOOK.SweepSeconds then
		hide(glint)
		return
	end
	glint.shown = true

	local camera = workspace.CurrentCamera.CFrame
	local eye = camera.Position
	local center = glint.box.Position
	local across = (camera.RightVector + camera.UpVector).Unit -- hướng quét: từ dưới trái lên trên phải
	local along = (camera.RightVector - camera.UpVector).Unit -- hướng của vệt
	local halfAcross = halfExtent(glint, across)
	local halfAlong = halfExtent(glint, along)
	local width = halfAcross * 2 * LOOK.Width
	local lineWidth = width / LOOK.Lines
	-- giữa vệt đi từ vừa khuất mép này tới vừa khuất mép kia
	local position = (time / LOOK.SweepSeconds * 2 - 1) * (halfAcross + width / 2)

	for i, line in glint.lines do
		local start = center + across * (position + (i - (LOOK.Lines + 1) / 2) * lineWidth)
		local lastHit = false
		for k, point in line.points do
			local target = start + along * halfAlong * ((k - 1) / (LOOK.Samples - 1) * 2 - 1)
			local ray = target - eye
			local hit = workspace:Raycast(eye, ray.Unit * (ray.Magnitude + glint.size.Magnitude), glint.params)
			if hit then
				point.WorldPosition = hit.Position - ray.Unit * LOOK.Lift
			end
			if k > 1 then
				local beam = line.beams[k - 1]
				beam.Enabled = hit ~= nil and lastHit
				beam.Width0 = lineWidth
				beam.Width1 = lineWidth
			end
			lastHit = hit ~= nil
		end
	end
end

function ItemGlint.Start()
	-- RenderStepped: vệt tính theo camera của đúng khung hình đang vẽ
	RunService.RenderStepped:Connect(function(dt: number)
		for handle, glint in glints do
			if handle:IsDescendantOf(workspace) then
				draw(glint)
			else
				removeGlint(handle) -- bị nhặt hoặc stream ra
			end
		end
		elapsed += dt
		if elapsed >= LOOK.RefreshSeconds then
			elapsed = 0
			refresh()
		end
	end)
end

return ItemGlint
