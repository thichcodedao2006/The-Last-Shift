--!strict
-- Controllers/Player/Interaction (cụm K3, client) · B3.2, B3.3
-- Tìm vật tương tác trước mặt, viền trắng quanh vật, vòng "E" và tên hành động,
-- Biểu tượng "E" cũng là nút: bấm hoặc giữ bằng ngón tay / chuột trái như phím E (makePress).
-- gửi Begin/Cancel, vòng tiến độ chạy theo giờ server (InteractStart, InteractEnd trên Player).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Net = require(ReplicatedStorage.Shared.Net)
local Cursor = require(script.Parent.Cursor)
local IconDraw = require(script.Parent.IconDraw)
local Input = require(script.Parent.Input)
local Items = require(script.Parent.Items)
local LineOfSight = require(ReplicatedStorage.Shared.Util.LineOfSight)

local INTERACTABLE_TAG = "Interactable"
local AIM_PADDING = 0.3    -- nới hộp của vật thêm bấy nhiêu stud mỗi phía cho vật nhỏ (chìa, vòi) dễ nhắm; 0 = phải trúng đúng hộp
local INSIDE_FACING = 0.85 -- mắt đang nằm trong hộp của vật (đứng giữa khung cửa…): chỉ chọn khi nhìn gần thẳng vào tâm vật
local TIE_DISTANCE = 0.05 -- hai vật cách nhau ít hơn bấy nhiêu stud trên tia thì coi là trùng (chung một vật thật)

local RING_SIZE = 56       -- đường kính vòng, pixel
local RING_THICKNESS = 5   -- độ dày vòng, pixel

-- Giao diện gọn (vật có InteractCompact, ví dụ cửa): phím "E" ở tâm màn hình, thanh tiến độ ngang bên dưới
local KEY_SIZE = 30        -- cạnh ô phím E, pixel
local BAR_WIDTH = 64       -- thanh tiến độ, pixel
local BAR_HEIGHT = 5
local BAR_GAP = 8          -- khoảng cách từ ô phím xuống thanh

-- Biểu tượng E là nút bấm
local PRESS_PAD = 10       -- vùng bấm rộng hơn hình bấy nhiêu pixel mỗi phía
local TOUCH_KEY_SIZE = 44  -- điện thoại: ô phím E ở tâm to hơn cho vừa ngón tay
local PAPER = Color3.fromRGB(232, 223, 200) -- điện thoại: màu hình bàn tay thay chữ E (cùng nút Run / Slow)
local TOUCH_PROMPT_Y = 36  -- điện thoại: vòng E nằm dưới tâm màn hình bấy nhiêu pixel (chỗ cũ 75% bị thanh túi đồ đè)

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
local pressInput: InputObject? = nil -- ngón tay / chuột đang giữ trên nút E (nil: không giữ bằng nút)
local pressButtons: { TextButton } = {} -- vùng bấm phủ lên vòng E và ô E ở tâm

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

-- Vật thật mà node ẩn trỏ tới (ObjectValue "Vat", World Contract). Vật chưa tải về client (StreamingEnabled) thì nil
local function visualOf(instance: Instance): Instance?
	local vat = instance:FindFirstChild("Vat")
	local value = if vat and vat:IsA("ObjectValue") then vat.Value else nil
	return if value and value:IsDescendantOf(workspace) then value else nil
end

-- Hộp để nhắm: TaskNode là part ẩn 1×1×1 đặt trong vật thật, nên có Vat thì nhắm theo hộp của vật thật
-- (tủ chìa, xe máy); không có Vat thì theo chính vật (cửa, bảng giao việc…)
local function boxOf(instance: Instance): (CFrame?, Vector3?)
	local target = visualOf(instance) or instance
	if target:IsA("BasePart") then
		return target.CFrame, target.Size
	elseif target:IsA("Model") then
		return target:GetBoundingBox()
	end
	return nil, nil
end

-- Tia từ tâm màn hình đi vào hộp ở khoảng cách nào (nil: không trúng). inside = mắt đang nằm trong hộp
local function rayEnter(origin: Vector3, dir: Vector3, cf: CFrame, size: Vector3): (number?, boolean)
	local o = cf:PointToObjectSpace(origin)
	local d = cf:VectorToObjectSpace(dir)
	local half = size / 2 + Vector3.one * AIM_PADDING
	if math.abs(o.X) <= half.X and math.abs(o.Y) <= half.Y and math.abs(o.Z) <= half.Z then
		return 0, true
	end
	local tMin, tMax = 0, math.huge
	for _, axis in { "X", "Y", "Z" } do
		local oa: number = (o :: any)[axis]
		local da: number = (d :: any)[axis]
		local h: number = (half :: any)[axis]
		if math.abs(da) < 1e-6 then
			if math.abs(oa) > h then
				return nil, false -- tia song song với mặt hộp và nằm ngoài hộp
			end
		else
			local t1, t2 = (-h - oa) / da, (h - oa) / da
			if t1 > t2 then
				t1, t2 = t2, t1
			end
			tMin = math.max(tMin, t1)
			tMax = math.min(tMax, t2)
			if tMin > tMax then
				return nil, false
			end
		end
	end
	return tMin, false
end

-- Vật "Interactable" mà tia từ tâm màn hình đi trúng: trong tầm, State được dùng, không bị tường chắn.
-- Nhiều vật cùng nằm trên tia thì lấy vật gần mắt nhất.
local function findFocus(): Instance?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if character == nil or root == nil then
		return nil
	end
	local stateValue = player:GetAttribute("State")
	local state = if typeof(stateValue) == "string" then stateValue else "Alive"
	if state == "Hiding" then
		-- (Thành 17/12) Đang trốn: luôn chọn chỗ trốn mình đang ở (gần nhất trong tầm), không cần nhắm camera vào
		-- cửa tủ, để nút E "ra" hiện ngay
		local spot: Instance? = nil
		local spotDistance = math.huge
		for _, instance in CollectionService:GetTagged("HidingSpot") do
			if CollectionService:HasTag(instance, INTERACTABLE_TAG) and instance:GetAttribute("InteractDisabled") ~= true then
				local position = positionOf(instance)
				local range = instance:GetAttribute("InteractRange")
				if position and typeof(range) == "number" then
					local distance = (position - root.Position).Magnitude
					if distance <= range and distance < spotDistance then
						spot, spotDistance = instance, distance
					end
				end
			end
		end
		return spot
	end
	local camera = workspace.CurrentCamera
	local eye = camera.CFrame.Position
	local look = camera.CFrame.LookVector
	local ignore = { character }
	local best: Instance? = nil
	local bestDistance = math.huge
	local bestFacing = -1
	for _, instance in CollectionService:GetTagged(INTERACTABLE_TAG) do
		if instance:GetAttribute("InteractDisabled") == true then
			continue -- vật bị tắt (cửa khóa, bảng lúc chưa vào ca…)
		end
		local position = positionOf(instance) -- đo tầm theo node như server (Validate.Near dùng pivot)
		local range = instance:GetAttribute("InteractRange")
		if position == nil or typeof(range) ~= "number" or (position - root.Position).Magnitude > range then
			continue
		end
		if not stateAllowed(instance, state) then
			continue
		end
		local cf, size = boxOf(instance)
		if cf == nil or size == nil then
			continue
		end
		local distance, inside = rayEnter(eye, look, cf, size)
		if distance == nil or distance > bestDistance + TIE_DISTANCE then
			continue -- tâm màn hình không nằm trên vật, hoặc đã có vật gần hơn trên tia
		end
		local center = LineOfSight.CenterOf(instance)
		local toCenter = if center then center - eye else look
		local facing = if toCenter.Magnitude > 0.1 then look:Dot(toCenter.Unit) else 1
		if distance > bestDistance - TIE_DISTANCE and facing <= bestFacing then
			continue -- trùng hộp với vật đã chọn mà lệch tâm màn hình hơn
		end
		if inside and facing < INSIDE_FACING then
			continue -- mắt nằm trong hộp (khung cửa…) mà không nhìn vào vật
		end
		if instance:GetAttribute("InteractSight") == false or LineOfSight.CanSee(eye, instance, ignore) then
			best = instance
			bestDistance = distance
			bestFacing = facing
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

-- Bắt đầu tương tác với vật đang nhắm; trả về false nếu không có gì để làm
local function beginInteract(): boolean
	if focus == nil or holdingId ~= nil then
		return false
	end
	local id = focus:GetAttribute("InteractId")
	if typeof(id) ~= "string" then
		return false
	end
	holdingId = id
	Net.Fire("Interact", id, "Begin")
	return true
end

local function endInteract()
	if holdingId == nil then
		return
	end
	Net.Fire("Interact", holdingId, "Cancel")
	holdingId = nil
end

-- Vùng bấm trong suốt phủ lên biểu tượng E. Nhấn = Begin; thả thì nghe ở UserInputService (Start), nên trượt
-- ngón tay ra ngoài hay biểu tượng ẩn đi giữa chừng cũng không bị kẹt ở trạng thái đang giữ
local function makePress(parent: Frame)
	local button = Instance.new("TextButton")
	button.Name = "Press"
	button.Text = ""
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	button.Position = UDim2.fromOffset(-PRESS_PAD, -PRESS_PAD)
	button.Size = UDim2.new(1, PRESS_PAD * 2, 1, PRESS_PAD * 2)
	button.ZIndex = 10
	button.Parent = parent
	button.InputBegan:Connect(function(inputObject: InputObject)
		local kind = inputObject.UserInputType
		if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then
			return
		end
		if pressInput == nil and beginInteract() then
			pressInput = inputObject
		end
	end)
	table.insert(pressButtons, button)
end

local function buildUI()
	-- Điện thoại (không bàn phím): biểu tượng to hơn, nằm chỗ ngón tay với tới
	local phone = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	local keySize = if phone then TOUCH_KEY_SIZE else KEY_SIZE

	local gui = Instance.new("ScreenGui")
	gui.Name = "InteractionPrompt"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true -- tọa độ 0,5 trùng đúng tâm camera (không bị thanh trên cùng đẩy xuống)

	prompt = Instance.new("Frame")
	prompt.AnchorPoint = Vector2.new(0.5, 0.5)
	prompt.Position = if phone then UDim2.new(0.5, 0, 0.5, TOUCH_PROMPT_Y) else UDim2.fromScale(0.5, 0.75)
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
	keyBox.Size = if phone then UDim2.fromOffset(TOUCH_KEY_SIZE, TOUCH_KEY_SIZE) else UDim2.fromOffset(KEY_SIZE + 6, KEY_SIZE + 6)
	keyBox.BackgroundColor3 = Color3.new(0, 0, 0)
	keyBox.BackgroundTransparency = 0.5
	keyBox.Visible = false
	keyBox.Parent = prompt

	local boxCorner = Instance.new("UICorner")
	boxCorner.CornerRadius = if phone then UDim.new(0.5, 0) else UDim.new(0, 6)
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
	key.Text = if phone then "" else "E"
	key.Parent = prompt
	if phone then
		-- không có phím E để bấm: hình bàn tay, chạm vào là tương tác
		IconDraw.Draw(key, IconDraw.Hand, RING_SIZE * 0.8, PAPER, 2)
		key.Size = UDim2.fromScale(0.8, 0.8)
		key.Position = UDim2.fromScale(0.1, 0.1)
	end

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
	compact.Size = UDim2.fromOffset(keySize, keySize)
	compact.BackgroundColor3 = Color3.new(0, 0, 0)
	compact.BackgroundTransparency = 0.5
	compact.Visible = false
	compact.Parent = gui

	local keyCorner = Instance.new("UICorner")
	keyCorner.CornerRadius = if phone then UDim.new(0.5, 0) else UDim.new(0, 6)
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
	compactKey.Text = if phone then "" else "E"
	compactKey.Parent = compact
	if phone then
		IconDraw.Draw(compactKey, IconDraw.Hand, keySize, PAPER, 2)
	end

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

	makePress(prompt)
	makePress(compact)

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
	return if typeof(text) == "string" and text ~= "" then text else "Interact"
end

local function showPrompt(target: Instance?, visible: boolean, holding: boolean)
	local isCompact = target ~= nil and target:GetAttribute("InteractCompact") == true
	local isTap = target ~= nil and target:GetAttribute("InteractTap") == true
	prompt.Visible = visible and not isCompact
	compact.Visible = visible and isCompact
	barTrack.Visible = visible and isCompact and holding
	ringGroup.Visible = not isTap
	keyBox.Visible = isTap
	-- Chuột đang khoá ở tâm mà tay cầm đồ thì chuột trái là dùng đồ (Player/Items): nút E nhường, bấm phím E
	local usingItem = not UserInputService.TouchEnabled and not Cursor.IsFree() and Items.SelectedHasItem()
	for _, button in pressButtons do
		button.Interactable = not usingItem
	end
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
	highlight.Adornee = if player:GetAttribute("State") == "Hiding" then nil else focus -- trong tủ: không viền tủ
end

function Interaction.Start()
	buildUI()

	Input.Pressed:Connect(function(action)
		if action == "Interact" then
			beginInteract()
		end
	end)

	Input.Released:Connect(function(action)
		-- đang giữ bằng nút trên màn hình thì phím E thả ra không tính
		if action == "Interact" and pressInput == nil then
			endInteract()
		end
	end)

	-- Thả nút E: đúng ngón tay đã nhấn, hoặc chuột trái
	UserInputService.InputEnded:Connect(function(inputObject: InputObject)
		local held = pressInput
		if held == nil then
			return
		end
		local mouse = held.UserInputType == Enum.UserInputType.MouseButton1
			and inputObject.UserInputType == Enum.UserInputType.MouseButton1
		if inputObject == held or mouse then
			pressInput = nil
			endInteract()
		end
	end)

	RunService.RenderStepped:Connect(render)
end

return Interaction