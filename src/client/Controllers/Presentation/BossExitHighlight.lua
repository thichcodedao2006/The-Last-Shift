--!strict
-- Controllers/Presentation/BossExitHighlight (cụm K7 Trình bày, phía client)
-- Chỉ chỗ thoát của trận boss khi cổng đã mở (Quoc chọn phương án 3, 30/12): khung xanh sáng quanh cửa, biển EXIT
-- phía trên, và mũi tên nhìn xuyên kệ kèm số người đã đứng trong vùng thoát của cửa đó (vd 2/4; một người thì ẩn số).
--   - Đọc Attribute Phase, EscapeOpen của ReplicatedStorage.BossState (BossService ghi) và BossIn, State trên Player.
--   - Vị trí lấy từ map: part có Attribute BossGateBlock (ô cửa) và BossExit (vùng thoát), ghép theo cùng tên cổng.
--   - Chỉ là hình ảnh trên máy người chơi: không va chạm, không đổi luật thắng (BossService.allAtOneGate).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer

-- Thông số hình ảnh, không phải số cân bằng game
local LOOK = {
	Color = Color3.fromRGB(50, 235, 95),
	SignColor = Color3.fromRGB(10, 84, 42),
	SignTextColor = Color3.fromRGB(225, 255, 232),
	Thickness = 0.35, -- stud, bề rộng thanh khung
	Depth = 0.3,
	WallOffset = 1.15, -- stud từ tâm ô cửa ra mặt tường phía sảnh
	SignSize = Vector3.new(5.6, 2.1, 0.3),
	SignGap = 2, -- stud từ mép trên ô cửa tới biển EXIT, chừa chỗ cho biển WAREHOUSE 27 có sẵn trên cửa
	LightBrightness = 1,
	LightRange = 14,
	MarkerSize = UDim2.fromOffset(80, 64), -- px, xa hay gần vẫn to như nhau
	ArrowRows = 14, -- số vạch ngang ghép thành đầu mũi tên
	RefreshSeconds = 0.2, -- đếm lại người trong vùng thoát
	ScanSeconds = 2, -- tìm lại cổng chưa tải về máy
}
local FONT = Font.new("rbxasset://fonts/families/SpecialElite.json") -- như HUD/Clock

local RENDER_NAME = "BossExitMarkers"

local BossExitHighlight = {}

type Gate = { exit: BasePart, marker: Frame, count: TextLabel }

local folder: Folder? = nil
local gui: ScreenGui? = nil
local shown: { [string]: Gate } = {}

local function makePart(name: string, size: Vector3, cframe: CFrame, color: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Size = size
	part.CFrame = cframe
	part.Parent = parent
	return part
end

local function makeText(size: UDim2, position: UDim2, text: string, color: Color3, parent: Instance): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.FontFace = FONT
	label.TextScaled = true
	label.TextColor3 = color
	label.Size = size
	label.Position = position
	label.Text = text
	label.Parent = parent
	return label
end

local function buildFrame(block: BasePart, exit: BasePart, parent: Instance)
	-- Hướng từ vùng thoát ra sảnh, theo trục dày của ô cửa
	local normal = block.CFrame.LookVector
	if normal:Dot(block.Position - exit.Position) < 0 then
		normal = -normal
	end
	local center = block.Position + normal * LOOK.WallOffset
	local face = CFrame.lookAt(center, center + normal) -- mặt Front quay ra sảnh
	local width, height, t = block.Size.X, block.Size.Y, LOOK.Thickness

	for _, side in { -1, 1 } do
		local bar = makePart(
			"Side",
			Vector3.new(t, height, LOOK.Depth),
			face * CFrame.new(side * (width + t) / 2, 0, 0),
			LOOK.Color,
			parent
		)
		local light = Instance.new("PointLight")
		light.Color = LOOK.Color
		light.Brightness = LOOK.LightBrightness
		light.Range = LOOK.LightRange
		light.Parent = bar
	end
	makePart(
		"Top",
		Vector3.new(width, t, LOOK.Depth),
		face * CFrame.new(0, (height - t) / 2, 0),
		LOOK.Color,
		parent
	)

	local signY = height / 2 + LOOK.SignGap + LOOK.SignSize.Y / 2
	local sign = makePart("Sign", LOOK.SignSize, face * CFrame.new(0, signY, 0), LOOK.SignColor, parent)
	local surface = Instance.new("SurfaceGui")
	surface.Face = Enum.NormalId.Front
	surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surface.PixelsPerStud = 50
	surface.LightInfluence = 0
	surface.Parent = sign
	makeText(UDim2.fromScale(0.9, 0.8), UDim2.fromScale(0.05, 0.18), "EXIT", LOOK.SignTextColor, surface)
end

-- Mũi tên chỉ xuống ở nửa dưới của bảng, ghép từ các vạch ngang vì font không có ký tự mũi tên
local function makeArrow(marker: Frame)
	local function row(width: number, y: number, height: number)
		local frame = Instance.new("Frame")
		frame.AnchorPoint = Vector2.new(0.5, 0)
		frame.Position = UDim2.fromScale(0.5, y)
		frame.Size = UDim2.new(width, 0, height, 1) -- dày thêm 1 px để các vạch không hở
		frame.BackgroundColor3 = LOOK.Color
		frame.BorderSizePixel = 0
		frame.Parent = marker
	end
	row(0.16, 0.54, 0.18)
	local step = 0.26 / LOOK.ArrowRows
	for i = 0, LOOK.ArrowRows - 1 do
		row(0.42 * (1 - i / LOOK.ArrowRows), 0.72 + i * step, step)
	end
end

-- Mũi tên và số người. Vẽ trên ScreenGui theo vị trí cổng trên màn hình nên không bị kệ hay tường che
local function buildMarker(): (Frame, TextLabel)
	local screen = gui
	if screen == nil then
		screen = Instance.new("ScreenGui")
		screen.Name = "BossExitMarkers"
		screen.ResetOnSpawn = false
		screen.IgnoreGuiInset = true
		screen.DisplayOrder = 0 -- dưới BossHUD, sổ nhiệm vụ, sơ đồ
		screen.Parent = player:WaitForChild("PlayerGui")
		gui = screen
	end
	local marker = Instance.new("Frame")
	marker.Name = "Marker"
	marker.BackgroundTransparency = 1
	marker.AnchorPoint = Vector2.new(0.5, 1) -- mũi tên chỉ vào đúng điểm
	marker.Size = LOOK.MarkerSize
	marker.Visible = false
	marker.Parent = screen
	local count = makeText(UDim2.fromScale(1, 0.5), UDim2.fromScale(0, 0), "", LOOK.Color, marker)
	count.TextStrokeTransparency = 0.35
	makeArrow(marker)
	return marker, count
end

local function placeMarkers()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	for _, gate in shown do
		local top = gate.exit.Position + Vector3.new(0, gate.exit.Size.Y / 2, 0)
		local at, onScreen = camera:WorldToViewportPoint(top)
		gate.marker.Visible = onScreen
		gate.marker.Position = UDim2.fromOffset(at.X, at.Y)
	end
end

local function clear()
	if folder then
		folder:Destroy()
		folder = nil
	end
	if gui then
		gui:Destroy()
		gui = nil
	end
	table.clear(shown)
end

-- Cổng ở xa có thể chưa tải về máy (StreamingEnabled): gọi lại mỗi ScanSeconds, cổng nào đủ part thì dựng.
-- Đã dựng rồi thì giữ nguyên dù map bị gỡ khỏi máy, vì khung và mũi tên là part riêng.
local function buildMissing()
	local arena = workspace:FindFirstChild("KhuBoss")
	if arena == nil then
		return
	end
	local exits: { [string]: BasePart } = {}
	local blocks: { [string]: BasePart } = {}
	for _, part in arena:GetDescendants() do
		if part:IsA("BasePart") then
			local exit = part:GetAttribute("BossExit")
			local block = part:GetAttribute("BossGateBlock")
			if typeof(exit) == "string" then
				exits[exit] = part
			elseif typeof(block) == "string" then
				blocks[block] = part
			end
		end
	end
	for id, exit in exits do
		local block = blocks[id]
		if block and shown[id] == nil then
			local parent = folder
			if parent == nil then
				parent = Instance.new("Folder")
				parent.Name = "BossExitHighlight"
				parent.Parent = workspace
				folder = parent
			end
			buildFrame(block, exit, parent :: Folder)
			local marker, count = buildMarker()
			shown[id] = { exit = exit, marker = marker, count = count }
		end
	end
end

-- Cùng cách tính với BossService: gốc nhân vật nằm trong hộp vùng thoát và đang Alive
local function isInside(p: Player, exit: BasePart): boolean
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") or p:GetAttribute("State") ~= "Alive" then
		return false
	end
	local rel = exit.CFrame:PointToObjectSpace(root.Position)
	local half = exit.Size / 2
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

local function updateCounts()
	local team = {}
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("BossIn") == true then
			table.insert(team, p)
		end
	end
	for _, gate in shown do
		local inside = 0
		for _, p in team do
			if isInside(p, gate.exit) then
				inside += 1
			end
		end
		gate.count.Text = if #team > 1 then `{inside}/{#team}` else ""
	end
end

function BossExitHighlight.Start()
	local state = ReplicatedStorage:WaitForChild("BossState")
	local running = false

	local function shouldShow(): boolean
		return state:GetAttribute("EscapeOpen") == true
			and state:GetAttribute("Phase") == "Fight"
			and player:GetAttribute("BossIn") == true
	end

	local function refresh()
		if running or not shouldShow() then
			return
		end
		running = true
		local scanAt = 0
		RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Last.Value, placeMarkers)
		while shouldShow() do
			if os.clock() >= scanAt then
				scanAt = os.clock() + LOOK.ScanSeconds
				buildMissing()
			end
			updateCounts()
			task.wait(LOOK.RefreshSeconds)
		end
		RunService:UnbindFromRenderStep(RENDER_NAME)
		clear()
		running = false
	end

	state:GetAttributeChangedSignal("EscapeOpen"):Connect(refresh)
	state:GetAttributeChangedSignal("Phase"):Connect(refresh)
	player:GetAttributeChangedSignal("BossIn"):Connect(refresh)
	refresh()
end

return BossExitHighlight
