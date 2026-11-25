--!strict
-- Controllers/Player/Interaction (cụm K3, client) · B3.2, B3.3
-- Tìm vật tương tác trước mặt, viền trắng quanh vật, vòng "E" và tên hành động,
-- gửi Begin/Cancel, vòng tiến độ chạy theo giờ server (InteractStart, InteractEnd trên Player).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)
local Input = require(script.Parent.Input)
local LineOfSight = require(ReplicatedStorage.Shared.Util.LineOfSight)

local INTERACTABLE_TAG = "Interactable"
local MIN_FACING = 0.5 -- cos 60°: vật phải nằm trong khoảng 60° quanh hướng nhìn

local RING_SIZE = 56       -- đường kính vòng, pixel
local RING_THICKNESS = 5   -- độ dày vòng, pixel

-- Giao diện gọn (vật có InteractCompact, ví dụ cửa): phím "E" ở tâm màn hình, thanh tiến độ ngang bên dưới
local KEY_SIZE = 30        -- cạnh ô phím E, pixel
local BAR_WIDTH = 64       -- thanh tiến độ, pixel
local BAR_HEIGHT = 5
local BAR_GAP = 8          -- khoảng cách từ ô phím xuống thanh

-- Nửa đầu hiện, nửa sau ẩn, đổi đột ngột ở giữa: dùng để che nửa vòng tròn
local HALF_MASK = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.5, 0),
	NumberSequenceKeypoint.new(0.501, 1),
	NumberSequenceKeypoint.new(1, 1),
})

local Interaction = {}

local player = Players.LocalPlayer

local focus: Instance? = nil     -- vật đang nhắm tới
local holdingId: string? = nil   -- mã vật đang giữ E (đã gửi Begin)

local prompt: Frame          -- cả cụm vòng và chữ
local label: TextLabel       -- tên hành động dưới vòng
local rightGradient: UIGradient
local leftGradient: UIGradient
local compact: Frame         -- ô phím E ở tâm màn hình (giao diện gọn)
local barTrack: Frame        -- nền thanh tiến độ ngang, chỉ hiện khi đang giữ E
local barFill: Frame         -- phần đã đầy của thanh
local highlight: Highlight   -- một Highlight dùng chung, đổi Adornee theo vật
local ringGroup: Frame       -- vòng nền và vòng tiến độ (ẩn với vật mở mini game)
local keyBox: Frame          -- ô nền cho chữ E khi vật mở mini game

local function positionOf(instance: Instance): Vector3?
	if instance:IsA("BasePart") then
		return instance.Position
	elseif instance:IsA("Model") then
		return instance:GetPivot().Position
	end
	return nil
end

local function minigameOpen(): boolean
	local kind = player:GetAttribute("InteractMinigame")
	return typeof(kind) == "string" and kind ~= ""
end

-- Server ghi InteractStates ("Alive,Hiding") lên vật: State của mình không có trong đó thì không hiện "E"
local function stateAllowed(instance: Instance, state: string): boolean
	local list = instance:GetAttribute("InteractStates")
	if typeof(list) ~= "string" then
		return true -- vật chưa có Attribute (server bản cũ): để server quyết
	end
	return table.find(string.split(list, ","), state) ~= nil
end

-- Vật "Interactable" trong tầm, State hiện tại được dùng, không bị tường chắn, gần tâm màn hình nhất
local function findFocus(): Instance?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if character == nil or root == nil then
		return nil
	end
	local stateValue = player:GetAttribute("State")
	local state = if typeof(stateValue) == "string" then stateValue else "Alive"
	local camera = workspace.CurrentCamera
	local eye = camera.CFrame.Position
	local look = camera.CFrame.LookVector
	local ignore = { character }
	local best: Instance? = nil
	local bestFacing = MIN_FACING
	for _, instance in CollectionService:GetTagged(INTERACTABLE_TAG) do
		if instance:GetAttribute("InteractDisabled") == true then
			continue -- vật bị tắt (cửa khóa...): không hiện "E", để vật khác phía sau được chọn
		end
		local position = positionOf(instance) -- đo tầm như server (Validate.Near dùng pivot)
		local center = LineOfSight.CenterOf(instance) -- đo hướng nhìn theo tâm vật
		local range = instance:GetAttribute("InteractRange")
		-- Xét State sau khi đã trong tầm: chỉ vài vật gần mới phải tách chuỗi
		if position and center and typeof(range) == "number" and (position - root.Position).Magnitude <= range
			and stateAllowed(instance, state) then
			local toTarget = center - eye
			local facing = if toTarget.Magnitude > 0.1 then look:Dot(toTarget.Unit) else 1
			-- Chỉ bắn tia khi vật này có thể thắng: ít raycast, vật đầu tiên qua được là tốt nhất hiện tại
			if facing >= bestFacing
				and (instance:GetAttribute("InteractSight") == false or LineOfSight.CanSee(eye, instance, ignore)) then
				best = instance
				bestFacing = facing
			end
		end
	end
	return best
end

-- Một vòng tròn chỉ có viền, thu vào RING_THICKNESS để viền không bị khung cắt mất
local function makeRing(parent: Instance, color: Color3, transparency: number): (Frame, UIStroke)
	local ring = Instance.new("Frame")
	ring.BackgroundTransparency = 1
	ring.Size = UDim2.new(1, -RING_THICKNESS * 2, 1, -RING_THICKNESS * 2)
	ring.Position = UDim2.fromOffset(RING_THICKNESS, RING_THICKNESS)

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = ring

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = RING_THICKNESS
	stroke.Color = color
	stroke.Transparency = transparency
	stroke.Parent = ring

	ring.Parent = parent
	return ring, stroke
end

-- Một nửa vòng tiến độ: khung chỉ rộng nửa vòng (cắt phần thừa), bên trong là vòng tròn đầy đủ
-- có gradient che nửa; xoay gradient thì phần lộ ra trong khung tăng dần
local function makeHalf(parent: Instance, isRight: boolean): UIGradient
	local clip = Instance.new("Frame")
	clip.BackgroundTransparency = 1
	clip.ClipsDescendants = true
	clip.Size = UDim2.fromScale(0.5, 1)
	clip.Position = if isRight then UDim2.fromScale(0.5, 0) else UDim2.fromScale(0, 0)
	clip.Parent = parent

	local ring, stroke = makeRing(clip, Color3.new(1, 1, 1), 0)
	-- Vòng rộng gấp đôi khung, đặt sao cho tâm vòng trùng tâm cụm
	ring.Size = UDim2.new(2, -RING_THICKNESS * 2, 1, -RING_THICKNESS * 2)
	ring.Position = if isRight
		then UDim2.new(-1, RING_THICKNESS, 0, RING_THICKNESS)
		else UDim2.fromOffset(RING_THICKNESS, RING_THICKNESS)

	local gradient = Instance.new("UIGradient")
	gradient.Transparency = HALF_MASK
	gradient.Rotation = if isRight then 0 else 180 -- tiến độ 0: cả 2 nửa đều ẩn
	gradient.Parent = stroke
	return gradient
end

-- progress 0–1: nửa phải đầy trong 0–0,5, nửa trái đầy trong 0,5–1 (chiều kim đồng hồ từ 12 giờ)
local function setProgress(progress: number)
	rightGradient.Rotation = math.clamp(progress * 360, 0, 180)
	leftGradient.Rotation = 180 + math.clamp((progress - 0.5) * 360, 0, 180)
	barFill.Size = UDim2.fromScale(math.clamp(progress, 0, 1), 1)
end

local function buildUI()
	local gui = Instance.new("ScreenGui")
	gui.Name = "InteractionPrompt"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true -- tọa độ 0,5 trùng đúng tâm camera (không bị thanh trên cùng đẩy xuống)

	prompt = Instance.new("Frame")
	prompt.AnchorPoint = Vector2.new(0.5, 0.5)
	prompt.Position = UDim2.fromScale(0.5, 0.75)
	prompt.Size = UDim2.fromOffset(RING_SIZE, RING_SIZE)
	prompt.BackgroundTransparency = 1
	prompt.Visible = false
	prompt.Parent = gui

	-- Vòng nền và hai nửa vòng tiến độ gom vào một khung để ẩn cả cụm khi vật mở mini game
	ringGroup = Instance.new("Frame")
	ringGroup.Name = "Ring"
	ringGroup.BackgroundTransparency = 1
	ringGroup.Size = UDim2.fromScale(1, 1)
	ringGroup.Parent = prompt

	makeRing(ringGroup, Color3.new(0, 0, 0), 0.5)
	rightGradient = makeHalf(ringGroup, true)
	leftGradient = makeHalf(ringGroup, false)

	-- Vật mở mini game: chỉ một ô phím E, bấm là mở, không giữ
	keyBox = Instance.new("Frame")
	keyBox.Name = "KeyBox"
	keyBox.AnchorPoint = Vector2.new(0.5, 0.5)
	keyBox.Position = UDim2.fromScale(0.5, 0.5)
	keyBox.Size = UDim2.fromOffset(KEY_SIZE + 6, KEY_SIZE + 6)
	keyBox.BackgroundColor3 = Color3.new(0, 0, 0)
	keyBox.BackgroundTransparency = 0.5
	keyBox.Visible = false
	keyBox.Parent = prompt

	local boxCorner = Instance.new("UICorner")
	boxCorner.CornerRadius = UDim.new(0, 6)
	boxCorner.Parent = keyBox

	local boxStroke = Instance.new("UIStroke")
	boxStroke.Color = Color3.new(1, 1, 1)
	boxStroke.Thickness = 1.5
	boxStroke.Transparency = 0.3
	boxStroke.Parent = keyBox

	-- Chữ E ở giữa vòng
	local key = Instance.new("TextLabel")
	key.Size = UDim2.fromScale(1, 1)
	key.BackgroundTransparency = 1
	key.Font = Enum.Font.GothamBold
	key.TextSize = 22
	key.TextColor3 = Color3.new(1, 1, 1)
	key.TextStrokeTransparency = 0.5
	key.Text = "E"
	key.Parent = prompt

	-- Tên hành động dưới vòng
	label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 1, 6)
	label.Size = UDim2.fromOffset(240, 22)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 16
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.4
	label.Text = ""
	label.Parent = prompt

	-- Giao diện gọn: ô phím E ở tâm màn hình
	compact = Instance.new("Frame")
	compact.Name = "Compact" -- Crosshair tìm theo tên này để ẩn chấm khi ô E hiện
	compact.AnchorPoint = Vector2.new(0.5, 0.5)
	compact.Position = UDim2.fromScale(0.5, 0.5)
	compact.Size = UDim2.fromOffset(KEY_SIZE, KEY_SIZE)
	compact.BackgroundColor3 = Color3.new(0, 0, 0)
	compact.BackgroundTransparency = 0.5
	compact.Visible = false
	compact.Parent = gui

	local keyCorner = Instance.new("UICorner")
	keyCorner.CornerRadius = UDim.new(0, 6)
	keyCorner.Parent = compact

	local keyStroke = Instance.new("UIStroke")
	keyStroke.Color = Color3.new(1, 1, 1)
	keyStroke.Thickness = 1.5
	keyStroke.Transparency = 0.3
	keyStroke.Parent = compact

	local compactKey = Instance.new("TextLabel")
	compactKey.Size = UDim2.fromScale(1, 1)
	compactKey.BackgroundTransparency = 1
	compactKey.Font = Enum.Font.GothamBold
	compactKey.TextSize = 18
	compactKey.TextColor3 = Color3.new(1, 1, 1)
	compactKey.Text = "E"
	compactKey.Parent = compact

	-- Thanh tiến độ ngang dưới ô phím
	barTrack = Instance.new("Frame")
	barTrack.AnchorPoint = Vector2.new(0.5, 0)
	barTrack.Position = UDim2.new(0.5, 0, 1, BAR_GAP)
	barTrack.Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT)
	barTrack.BackgroundColor3 = Color3.new(0, 0, 0)
	barTrack.BackgroundTransparency = 0.5
	barTrack.BorderSizePixel = 0
	barTrack.Visible = false
	barTrack.Parent = compact

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0.5, 0)
	trackCorner.Parent = barTrack

	barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(0, 1)
	barFill.BackgroundColor3 = Color3.new(1, 1, 1)
	barFill.BorderSizePixel = 0
	barFill.Parent = barTrack

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0.5, 0)
	fillCorner.Parent = barFill

	-- Viền trắng quanh vật đang nhắm
	highlight = Instance.new("Highlight")
	highlight.FillTransparency = 1                          -- không tô kín, chỉ viền
	highlight.OutlineColor = Color3.new(1, 1, 1)
	highlight.OutlineTransparency = 0
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded -- vật khuất sau tường thì không thấy viền
	highlight.Adornee = nil
	highlight.Parent = gui

	setProgress(0)
	gui.Parent = player:WaitForChild("PlayerGui")
end

local function textOf(instance: Instance): string
	local text = instance:GetAttribute("InteractText")
	return if typeof(text) == "string" and text ~= "" then text else "Tương tác"
end

local function showPrompt(target: Instance?, visible: boolean, holding: boolean)
	local isCompact = target ~= nil and target:GetAttribute("InteractCompact") == true
	local isTap = target ~= nil and target:GetAttribute("InteractTap") == true
	prompt.Visible = visible and not isCompact
	compact.Visible = visible and isCompact
	barTrack.Visible = visible and isCompact and holding
	ringGroup.Visible = not isTap
	keyBox.Visible = isTap
end

-- Mỗi frame: nếu server đang đếm thì vẽ tiến độ; nếu không thì tìm vật trước mặt
local function render()
	-- Mini game đang mở: panel đã thay chỗ prompt, không vẽ vòng hay viền
	if minigameOpen() then
		prompt.Visible = false
		compact.Visible = false
		highlight.Adornee = nil
		return
	end
	local id = player:GetAttribute("InteractId")
	if typeof(id) == "string" and id ~= "" then
		local start = player:GetAttribute("InteractStart")
		local finish = player:GetAttribute("InteractEnd")
		if typeof(start) == "number" and typeof(finish) == "number" then
			local now = workspace:GetServerTimeNow()
			setProgress(math.clamp((now - start) / math.max(finish - start, 0.001), 0, 1))
			showPrompt(focus, true, true)
		end
		return
	end

	setProgress(0)
	if holdingId == nil then
		focus = findFocus() -- đang giữ E thì giữ nguyên vật đã chọn
	end
	showPrompt(focus, focus ~= nil, false)
	label.Text = if focus then textOf(focus) else ""
	highlight.Adornee = focus
end

function Interaction.Start()
	buildUI()

	Input.Pressed:Connect(function(action)
		if action ~= "Interact" or focus == nil then
			return
		end
		local id = focus:GetAttribute("InteractId")
		if typeof(id) ~= "string" then
			return
		end
		holdingId = id
		Net.Fire("Interact", id, "Begin")
	end)

	Input.Released:Connect(function(action)
		if action ~= "Interact" or holdingId == nil then
			return
		end
		Net.Fire("Interact", holdingId, "Cancel")
		holdingId = nil
	end)

	RunService.RenderStepped:Connect(render)
end

return Interaction