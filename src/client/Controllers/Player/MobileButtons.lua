--!strict
-- Nút cảm ứng cho mobile: chỉ tạo giao diện và gắn vào Input, không xử lý hành động.
--   Run: giữ để chạy, thả thì thôi (như Shift). Giữ rồi kéo ngón tay thì vẫn xoay được camera.
--   Slow (nhỏ hơn): chạm để đi chậm, chạm lại thì thôi (như phím C).
-- Hai nút dựng bằng code. Nếu StarterGui có sẵn ScreenGui "MobileButtons" (thiết kế trong Studio) thì nút nào có
-- Attribute "Action" vẫn được gắn, và Run / Slow nào đã có trong đó thì không dựng thêm.
-- Đèn pin, ô đồ, USE / DROP nằm trên HUD/Hotbar; nút E ở Player/Interaction; Exit ở MinigameUI.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local IconDraw = require(script.Parent.IconDraw)
local Input = require(script.Parent.Input)
local Movement = require(script.Parent.Movement)

local GUI_NAME = "MobileButtons"

-- Hai nút xếp chéo ở góc dưới phải: Run sát mép phải, Slow thấp hơn và ở bên trái Run.
-- Game khoá nhảy nên không cần chừa chỗ cho nút nhảy của Roblox
local LOOK = {
	SmallScreen = 500, -- cạnh ngắn của màn ≤ số này là điện thoại
	Phone = { Run = 52, Slow = 40 }, -- đường kính, pixel
	Tablet = { Run = 76, Slow = 56 },
	-- Tính từ mép vùng an toàn; điện thoại không viền đã tự chừa thêm khoảng 24 px ở đáy
	Margin = Vector2.new(8, 8), -- Run cách mép phải, Slow cách đáy
	-- Bội số đường kính Run:
	RunLift = 0.8, -- mép dưới Run cách đáy; cao quá sẽ chạm nút sơ đồ (Minimap)
	SlowShift = 1.15, -- mép phải Slow cách mép phải Run
	TapPad = 5, -- vùng chạm của Slow rộng hơn hình
	DisplayOrder = 1, -- trên HUD, dưới mini game
	-- Màu giấy cũ của HUD (Clock, BossHUD) trên nền tối trong suốt; đang bật thì nền vàng đèn, hình tối
	Paper = Color3.fromRGB(232, 223, 200),
	Fill = Color3.fromRGB(24, 20, 16),
	FillOn = Color3.fromRGB(240, 196, 92),
	IconOn = Color3.fromRGB(43, 34, 25),
	FillTransparency = 0.4,
	FillOnTransparency = 0.1,
	RingTransparency = 0.35,
	PressScale = 0.92, -- nút lún xuống khi bật
	PressSeconds = 0.1,
}

local MobileButtons = {}

local player = Players.LocalPlayer

type Button = { root: Frame, face: Frame, scale: UIScale, icon: { Frame }, isOn: () -> boolean, shown: boolean? }

local function round(parent: Instance)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = parent
end

local function ring(parent: Instance, inset: number, thickness: number, transparency: number)
	local f = Instance.new("Frame")
	f.Name = "Ring"
	f.BackgroundTransparency = 1
	f.Position = UDim2.fromOffset(inset, inset)
	f.Size = UDim2.new(1, -inset * 2, 1, -inset * 2)
	f.Parent = parent
	round(f)
	local stroke = Instance.new("UIStroke")
	stroke.Color = LOOK.Paper
	stroke.Thickness = thickness
	stroke.Transparency = transparency
	stroke.Parent = f
end

local function makeButton(parent: Instance, name: string, icon: IconDraw.Icon, size: number, isOn: () -> boolean): Button
	local root = Instance.new("Frame")
	root.Name = name
	root.BackgroundTransparency = 1
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Size = UDim2.fromOffset(size, size)
	root.Parent = parent
	local scale = Instance.new("UIScale")
	scale.Parent = root
	local face = Instance.new("Frame")
	face.Name = "Face"
	face.BorderSizePixel = 0
	face.BackgroundColor3 = LOOK.Fill
	face.BackgroundTransparency = LOOK.FillTransparency
	face.Size = UDim2.fromScale(1, 1)
	face.Parent = root
	round(face)
	ring(root, 1, 1.5, LOOK.RingTransparency) -- viền ngoài
	ring(root, 4, 1, 0.8) -- viền mảnh bên trong
	return { root = root, face = face, scale = scale, icon = IconDraw.Draw(root, icon, size, LOOK.Paper, 3), isOn = isOn }
end

local function refresh(b: Button)
	local on = b.isOn()
	if b.shown == on then
		return
	end
	b.shown = on
	local info = TweenInfo.new(LOOK.PressSeconds)
	TweenService:Create(b.scale, info, { Scale = if on then LOOK.PressScale else 1 }):Play()
	b.face.BackgroundColor3 = if on then LOOK.FillOn else LOOK.Fill
	b.face.BackgroundTransparency = if on then LOOK.FillOnTransparency else LOOK.FillTransparency
	for _, line in b.icon do
		line.BackgroundColor3 = if on then LOOK.IconOn else LOOK.Paper
	end
end

-- Nút thiết kế sẵn trong Studio (nếu có): gắn theo Attribute "Action", trả về những hành động đã có nút
local function bindDesigned(playerGui: Instance): { [string]: boolean }
	local found: { [string]: boolean } = {}
	if StarterGui:FindFirstChild(GUI_NAME) == nil then
		return found
	end
	local gui = playerGui:WaitForChild(GUI_NAME, 10)
	if gui == nil or not gui:IsA("ScreenGui") then
		return found
	end
	gui.Enabled = true
	for _, child in gui:GetDescendants() do
		local action = child:GetAttribute("Action")
		if child:IsA("GuiButton") and typeof(action) == "string" then
			Input.BindButton(action :: Input.Action, child)
			found[action] = true
		end
	end
	return found
end

local function minigameOpen(): boolean
	local kind = player:GetAttribute("InteractMinigame")
	return typeof(kind) == "string" and kind ~= ""
end

function MobileButtons.Start()
	local playerGui = player:WaitForChild("PlayerGui")
	if not UserInputService.TouchEnabled then
		local designed = if StarterGui:FindFirstChild(GUI_NAME) then playerGui:WaitForChild(GUI_NAME, 10) else nil
		if designed and designed:IsA("ScreenGui") then
			designed.Enabled = false
		end
		return
	end
	local designed = bindDesigned(playerGui)

	local gui = Instance.new("ScreenGui")
	gui.Name = "TouchButtons"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = LOOK.DisplayOrder
	gui.Parent = playerGui

	local camera = workspace.CurrentCamera
	local view = if camera then camera.ViewportSize else Vector2.new(800, 400)
	local spec = if math.min(view.X, view.Y) <= LOOK.SmallScreen then LOOK.Phone else LOOK.Tablet
	local buttons: { Button } = {}
	local run: Button? = nil
	local slow: Button? = nil

	if not designed.Sprint then
		local b = makeButton(gui, "Run", IconDraw.Run, spec.Run, function()
			return Input.IsDown("Sprint")
		end)
		run = b
		table.insert(buttons, b)
	end
	if not designed.Crouch then
		local b = makeButton(gui, "Slow", IconDraw.Slow, spec.Slow, Movement.IsSlow)
		slow = b
		table.insert(buttons, b)
		local tap = Instance.new("TextButton")
		tap.Name = "Tap"
		tap.Text = ""
		tap.AutoButtonColor = false
		tap.BackgroundTransparency = 1
		tap.Position = UDim2.fromOffset(-LOOK.TapPad, -LOOK.TapPad)
		tap.Size = UDim2.new(1, LOOK.TapPad * 2, 1, LOOK.TapPad * 2)
		tap.ZIndex = 10
		tap.Parent = b.root
		tap.Activated:Connect(function()
			Input.Tap("Crouch")
		end)
	end

	-- Giữ Run. Nút là Frame không Active nên ngón tay đang giữ vẫn kéo xoay được camera.
	-- Thả thì nghe ở UserInputService: trượt ngón tay ra ngoài nút vẫn đang chạy, nhấc tay ở đâu cũng dừng
	local held: InputObject? = nil
	local function stopRun()
		if held then
			held = nil
			Input.Hold("Sprint", false)
		end
	end
	if run then
		run.root.InputBegan:Connect(function(inputObject: InputObject)
			local kind = inputObject.UserInputType
			if held == nil and (kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1) then
				held = inputObject
				Input.Hold("Sprint", true)
			end
		end)
	end
	UserInputService.InputEnded:Connect(function(inputObject: InputObject)
		local mouse = held ~= nil
			and held.UserInputType == Enum.UserInputType.MouseButton1
			and inputObject.UserInputType == Enum.UserInputType.MouseButton1
		if inputObject == held or mouse then
			stopRun()
		end
	end)
	player.CharacterAdded:Connect(stopRun)

	-- Xếp chéo ở góc dưới phải (tâm nút, tính từ góc)
	local m = LOOK.Margin
	if run then
		run.root.Position = UDim2.new(1, -m.X - spec.Run / 2, 1, -spec.Run * (LOOK.RunLift + 0.5))
	end
	if slow then
		slow.root.Position = UDim2.new(1, -m.X - spec.Run * LOOK.SlowShift - spec.Slow / 2, 1, -m.Y - spec.Slow / 2)
	end

	RunService.RenderStepped:Connect(function()
		local hidden = minigameOpen()
		gui.Enabled = not hidden
		if hidden then
			stopRun()
		end
		for _, b in buttons do
			refresh(b)
		end
	end)
end

return MobileButtons
