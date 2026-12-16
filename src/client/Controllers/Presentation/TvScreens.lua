--!strict
-- Controllers/Presentation/TvScreens (Thành 16/12) · màn hình nhiễu sọc trên TV
-- Server (Services/World/TvService) gắn tag TvManHinh cho part TV và Attribute TvOn. Mỗi TV dựng một tấm màn hình
-- (chỉ máy mình) đặt trước mặt TV, vẽ nhiễu sọc đen trắng bằng code (các dải ngang tô UIGradient xám ngẫu nhiên,
-- đổi liên tục, thêm vệt sáng chạy dọc), không cần ảnh/video. Kèm ánh sáng trắng xanh chập chờn.
-- TvOn = false (người chơi giữ E tắt TV): tắt màn hình và ánh sáng. Chỉ chạy nhiễu khi camera trong PlayDistance
-- stud cho nhẹ máy. Tiếng rè do WorldAudio phát (Vat_TiviNhieu), tắt bằng Attribute AmTat phía server.
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local TvScreens = {}

local TAG = "TvManHinh"

-- Thông số hình ảnh. TV có tấm đen ManHinhToi (cùng Model / cùng cha) thì màn hình lấy đúng khung tấm đó (rộng,
-- cao, tâm), đặt nhô ra trước nó Gap stud. Không có thì dùng tỉ lệ dưới đây so với part TV (đo theo tấm đen
-- TiVi căng tin 33 đã chỉnh khít khung, 17/12).
local LOOK = {
	Width = 0.979,
	Height = 0.897,
	Up = 0.037, -- tâm màn hình cao hơn tâm TV bấy nhiêu phần chiều cao
	-- Mặt kính (mặt trắng của mesh) nằm gần tâm TV theo bề dày, lùi sau viền; bề dày part TV còn tính cả thanh
	-- loa nhô ra dưới chân nên không dùng nửa bề dày. Tâm tấm màn hình đặt trước tâm TV bấy nhiêu phần bề dày:
	Front = 0.062,
	Gap = 0.005, -- stud: khe giữa tấm màn hình (dày 0,02) và tấm đen ManHinhToi (nếu TV có)
	Brightness = 1.2,
	PixelsPerStud = 60,
	Rows = 48, -- số dải ngang
	Stops = 20, -- số điểm màu mỗi dải (UIGradient tối đa 20)
	Patterns = 40, -- số mẫu dải dựng sẵn, mỗi khung hình bốc ngẫu nhiên
	FrameSeconds = 1 / 20, -- tốc độ nhiễu
	BandSpeed = 0.35, -- vệt sáng chạy dọc: phần màn hình mỗi giây
	PlayDistance = 60,
	LightColor = Color3.fromRGB(200, 212, 235),
	LightRange = 8,
	LightBrightness = 0.7,
	CheckSeconds = 0.25,
}

type Screen = {
	tv: BasePart,
	part: Part,
	gui: SurfaceGui,
	rows: { UIGradient },
	band: Frame,
	light: PointLight,
	near: boolean,
}

local screens: { [Instance]: Screen } = {}
local folder: Folder
local patterns: { ColorSequence } = {}

local function makePatterns()
	for _ = 1, LOOK.Patterns do
		local points = {}
		for k = 0, LOOK.Stops - 1 do
			local v = math.random()
			v = v * v -- nghiêng về tối, chấm trắng nổi hơn
			table.insert(points, ColorSequenceKeypoint.new(k / (LOOK.Stops - 1), Color3.new(v, v, v)))
		end
		table.insert(patterns, ColorSequence.new(points))
	end
end

local function build(tv: BasePart): Screen
	local size = tv.Size
	local part = Instance.new("Part")
	part.Name = "ManHinhNhieu"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	local width, height = size.X * LOOK.Width, size.Y * LOOK.Height
	local x, y, front = 0, size.Y * LOOK.Up, size.Z * LOOK.Front
	local plate = tv.Parent and tv.Parent:FindFirstChild("ManHinhToi")
	if plate and plate:IsA("BasePart") then
		-- khung tấm đen tính theo trục của TV (tấm xoay thế nào cũng được)
		local cf = tv.CFrame:ToObjectSpace(plate.CFrame)
		local half = plate.Size / 2
		local extent = Vector3.zero
		for _, axis in { cf.RightVector * half.X, cf.UpVector * half.Y, cf.LookVector * half.Z } do
			extent += Vector3.new(math.abs(axis.X), math.abs(axis.Y), math.abs(axis.Z))
		end
		width, height = extent.X * 2, extent.Y * 2
		x, y = cf.Position.X, cf.Position.Y
		-- mặt trước tấm đen (phía -Z của TV), đặt màn hình nhô ra trước nó Gap stud
		front = -cf.Position.Z + extent.Z + LOOK.Gap + 0.01 -- 0.01: nửa bề dày tấm màn hình
	end
	part.Size = Vector3.new(width, height, 0.02)
	part.CFrame = tv.CFrame * CFrame.new(x, y, -front)

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.LightInfluence = 0
	gui.Brightness = LOOK.Brightness
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = LOOK.PixelsPerStud
	gui.ClipsDescendants = true
	gui.Parent = part

	local back = Instance.new("Frame")
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.new(0, 0, 0)
	back.BorderSizePixel = 0
	back.ClipsDescendants = true
	back.Parent = gui

	local rows = {}
	for i = 0, LOOK.Rows - 1 do
		local row = Instance.new("Frame")
		row.BorderSizePixel = 0
		row.BackgroundColor3 = Color3.new(1, 1, 1)
		row.Size = UDim2.fromScale(1, 1 / LOOK.Rows)
		row.Position = UDim2.fromScale(0, i / LOOK.Rows)
		local gradient = Instance.new("UIGradient")
		gradient.Color = patterns[math.random(#patterns)]
		gradient.Parent = row
		row.Parent = back
		table.insert(rows, gradient)
	end

	local band = Instance.new("Frame")
	band.BorderSizePixel = 0
	band.BackgroundColor3 = Color3.new(1, 1, 1)
	band.BackgroundTransparency = 0.75
	band.Size = UDim2.fromScale(1, 0.08)
	band.ZIndex = 2
	band.Parent = back

	local light = Instance.new("PointLight")
	light.Color = LOOK.LightColor
	light.Range = LOOK.LightRange
	light.Brightness = LOOK.LightBrightness
	light.Shadows = false
	light.Parent = part

	part.Parent = folder
	return { tv = tv, part = part, gui = gui, rows = rows, band = band, light = light, near = false }
end

local function add(inst: Instance)
	if screens[inst] or not inst:IsA("BasePart") then
		return
	end
	screens[inst] = build(inst)
end

local function remove(inst: Instance)
	local screen = screens[inst]
	if screen then
		screens[inst] = nil
		screen.part:Destroy()
	end
end

-- bật/tắt + đo khoảng cách (chậm)
local function check()
	local camera = workspace.CurrentCamera
	local origin = if camera then camera.CFrame.Position else Vector3.zero
	for tv, screen in screens do
		if not tv:IsDescendantOf(workspace) then
			remove(tv)
			continue
		end
		local on = tv:GetAttribute("TvOn") ~= false
		screen.gui.Enabled = on
		screen.light.Enabled = on
		screen.near = on and (screen.part.Position - origin).Magnitude <= LOOK.PlayDistance
		if on then
			screen.light.Brightness = LOOK.LightBrightness * (0.6 + 0.4 * math.random())
		end
	end
end

-- vẽ một khung nhiễu (nhanh, chỉ TV đang bật và ở gần)
local function draw(clock: number)
	local bandY = (clock * LOOK.BandSpeed) % 1.2 - 0.1
	for _, screen in screens do
		if not screen.near then
			continue
		end
		for _, gradient in screen.rows do
			gradient.Color = patterns[math.random(#patterns)]
			gradient.Offset = Vector2.new(math.random() * 0.2 - 0.1, 0)
		end
		screen.band.Position = UDim2.fromScale(0, bandY)
	end
end

function TvScreens.Start()
	makePatterns()
	folder = Instance.new("Folder")
	folder.Name = "TvScreens"
	folder.Parent = workspace
	for _, inst in CollectionService:GetTagged(TAG) do
		add(inst)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)
	local slow, fast, clock = 0, 0, 0
	RunService.Heartbeat:Connect(function(dt: number)
		clock += dt
		slow += dt
		fast += dt
		if slow >= LOOK.CheckSeconds then
			slow = 0
			check()
		end
		if fast >= LOOK.FrameSeconds then
			fast = 0
			draw(clock)
		end
	end)
end

return TvScreens
