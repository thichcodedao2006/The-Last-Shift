--!strict
-- Thả chuột ra khỏi tâm màn hình khi có UI cần bấm (sổ giao ca, bảng giao việc, mini game).
-- UI gọi Cursor.Set("<lý do>", true/false). Mini game tự tính: Player.InteractMinigame khác "" là đang mở.
-- Hai lớp: một nút Modal ẩn (cách Roblox hỗ trợ) và đặt MouseBehavior = Default ngay sau camera mỗi frame.
-- Không đụng MouseIconEnabled: Crosshair lo việc hiện con trỏ, Wipe tự đổi con trỏ thành cái lau.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Cursor = {}

local player = Players.LocalPlayer
local reasons: { [string]: boolean } = {}
local modalButton: TextButton

local function minigameOpen(): boolean
	local kind = player:GetAttribute("InteractMinigame")
	return typeof(kind) == "string" and kind ~= ""
end

-- Bật/tắt một lý do thả chuột. Nhiều UI cùng mở thì chỉ khoá lại khi mọi lý do đã tắt.
function Cursor.Set(reason: string, free: boolean)
	reasons[reason] = if free then true else nil
end

function Cursor.IsFree(): boolean
	return next(reasons) ~= nil or minigameOpen()
end

function Cursor.Init(_controllers: { [string]: any })
	local gui = Instance.new("ScreenGui")
	gui.Name = "CursorFree"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -10

	modalButton = Instance.new("TextButton")
	modalButton.Name = "Modal"
	modalButton.Text = ""
	modalButton.BackgroundTransparency = 1
	modalButton.Size = UDim2.fromOffset(1, 1) -- 1 px ở góc, không chắn bấm
	modalButton.Modal = true
	modalButton.Visible = false
	modalButton.Parent = gui

	gui.Parent = player:WaitForChild("PlayerGui")
end

function Cursor.Start()
	-- Chạy ngay sau camera của Roblox (camera đặt LockCenter ở priority Camera)
	RunService:BindToRenderStep("CursorFree", Enum.RenderPriority.Camera.Value + 2, function()
		local free = Cursor.IsFree()
		modalButton.Visible = free
		if free then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	end)
end

return Cursor