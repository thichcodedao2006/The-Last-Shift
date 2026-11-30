--!strict
-- Controllers/Presentation/Crosshair (client)
-- Góc nhìn thứ nhất khóa chuột giữa màn hình (Camera: LockFirstPerson) nên con trỏ Roblox nằm ở tâm.
-- Ẩn con trỏ đó, thay bằng một chấm nhỏ ở tâm camera. Chuột được thả ra (mini game dùng Modal, menu ESC)
-- thì trả con trỏ lại và ẩn chấm. Ô phím E gọn của cửa (Interaction) đang hiện thì ẩn chấm để khỏi chồng lên.
-- Mobile không có con trỏ: chấm luôn hiện (nằm dưới mọi UI khác).
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local DOT_SIZE = 4                 -- đường kính chấm, pixel
local DOT_COLOR = Color3.new(1, 1, 1)
local DOT_TRANSPARENCY = 0.15
local OUTLINE_TRANSPARENCY = 0.5   -- viền đen mỏng để chấm vẫn thấy trên nền sáng

local Crosshair = {}

local player = Players.LocalPlayer
local dot: Frame
local wasLocked = false
local cursor: any = nil

-- Ô phím E gọn của cửa (Controllers/Player/Interaction, Frame tên "Compact") đang hiện không
local function compactPromptVisible(): boolean
	local gui = player:FindFirstChild("PlayerGui")
	local prompt = gui and gui:FindFirstChild("InteractionPrompt")
	local compact = prompt and prompt:FindFirstChild("Compact")
	return compact ~= nil and compact:IsA("GuiObject") and compact.Visible
end

local function buildUI()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Crosshair"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true -- tâm ScreenGui trùng tâm camera
	gui.DisplayOrder = -1     -- nằm dưới các UI khác

	dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromOffset(DOT_SIZE, DOT_SIZE)
	dot.BackgroundColor3 = DOT_COLOR
	dot.BackgroundTransparency = DOT_TRANSPARENCY
	dot.BorderSizePixel = 0
	dot.Visible = false
	dot.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = dot

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(0, 0, 0)
	stroke.Thickness = 1
	stroke.Transparency = OUTLINE_TRANSPARENCY
	stroke.Parent = dot

	gui.Parent = player:WaitForChild("PlayerGui")
end

-- Chạy sau camera và các UI khác (RenderPriority.Last): lúc chuột khóa ở tâm thì ở đây quyết định cuối cùng.
-- Lúc chuột được thả thì chỉ trả con trỏ đúng một lần, sau đó để mini game tự lo (Wipe tự bật/tắt con trỏ).
local function update()
	-- Hỏi Cursor trước: lúc thả bằng Modal, MouseBehavior có thể vẫn đọc ra LockCenter
	local free = cursor ~= nil and cursor.IsFree()
	local locked = not free and UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
	if locked then
		UserInputService.MouseIconEnabled = false
	elseif wasLocked then
		UserInputService.MouseIconEnabled = true -- vừa thả chuột
	end
	wasLocked = locked
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
	dot.Visible = (locked or touchOnly) and not compactPromptVisible()
end

function Crosshair.Init(controllers: { [string]: any })
	cursor = controllers.Cursor
end

function Crosshair.Start()
	buildUI()
	RunService:BindToRenderStep("Crosshair", Enum.RenderPriority.Last.Value, update)
end

return Crosshair