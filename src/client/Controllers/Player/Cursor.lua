--!strict
-- Thả chuột ra khỏi tâm màn hình khi có UI cần bấm (sổ giao ca, bảng giao việc, mini game).
-- UI gọi Cursor.Set("<lý do>", true/false). Mini game tự tính: Player.InteractMinigame khác "" là đang mở.
-- Hai lớp: một nút Modal ẩn (cách Roblox hỗ trợ) và đặt MouseBehavior = Default ngay sau camera mỗi frame.
-- Không đụng MouseIconEnabled: Crosshair lo việc hiện con trỏ, Wipe tự đổi con trỏ thành cái lau.
-- Chống giật camera khi đóng UI: lúc chuột thả, camera Roblox vẫn nhận chuyển động chuột (rê chuột lên để
-- bấm UI) và cộng dồn, lúc khoá lại còn có cú nhảy con trỏ về tâm, nên đóng sổ / bảng xong camera giật lên.
--   1. Chặn từ gốc: lúc chuột thả và RELOCK_HOLD_SECONDS sau khi khoá lại, MouseDeltaSensitivity = 0 nên
--      camera không nhận chuyển động nào để dồn; hết thời gian thì trả lại độ nhạy cũ.
--   2. Lưới an toàn: trong cùng khoảng đó giữ hướng camera như lúc mở UI (ghi đè sau camera Roblox, trước khi
--      vẽ frame). Bước 1 chặn được thì bước này không đổi gì nên không thấy camera bị kéo về.
-- Hết đêm (thắng / thua): NightState.Phase hoặc BossState.Phase = "Ended" thì tự thả chuột để bấm màn tổng kết,
-- và phím Ctrl không khoá lại được nữa (21/12).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Cursor = {}

local RELOCK_HOLD_SECONDS = 0.15
local ENDED_REASON = "NightEnded"
local END_STATES = { "NightState", "BossState" } -- ReplicatedStorage.<tên>, Attribute Phase = "Ended" là hết đêm

local player = Players.LocalPlayer
local reasons: { [string]: boolean } = {}
local modalButton: TextButton
local heldRotation: CFrame? = nil -- hướng camera lúc vừa thả chuột
local holdUntil = 0 -- vừa khoá lại: giữ hướng tới mốc này
local savedSensitivity: number? = nil -- MouseDeltaSensitivity trước khi tắt (nil = đang không tắt)
local input: any = nil -- Controller Input, lấy ở Init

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

function Cursor.Init(controllers: { [string]: any })
	input = controllers.Input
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
	-- Ctrl: người chơi tự thả / khoá chuột
	if input then
		input.Pressed:Connect(function(action: string)
			if action == "CursorToggle" and not reasons[ENDED_REASON] then
				Cursor.Set("CtrlToggle", not reasons.CtrlToggle)
			end
		end)
	end
	-- Thắng / thua: thả chuột luôn, bỏ trạng thái Ctrl
	for _, stateName in END_STATES do
		task.spawn(function()
			local state = ReplicatedStorage:WaitForChild(stateName, math.huge)
			local function check()
				if state:GetAttribute("Phase") == "Ended" then
					reasons.CtrlToggle = nil
					Cursor.Set(ENDED_REASON, true)
				end
			end
			state:GetAttributeChangedSignal("Phase"):Connect(check)
			check()
		end)
	end
	-- Chạy ngay sau camera của Roblox (camera đặt LockCenter ở priority Camera)
	RunService:BindToRenderStep("CursorFree", Enum.RenderPriority.Camera.Value + 2, function()
		local free = Cursor.IsFree()
		modalButton.Visible = free
		local camera = workspace.CurrentCamera
		if free then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			if heldRotation == nil then
				heldRotation = camera.CFrame.Rotation
			end
			holdUntil = 0
		elseif heldRotation and holdUntil == 0 then
			holdUntil = os.clock() + RELOCK_HOLD_SECONDS
		end
		local rotation = heldRotation
		if rotation then
			if savedSensitivity == nil then
				savedSensitivity = UserInputService.MouseDeltaSensitivity
				UserInputService.MouseDeltaSensitivity = 0
			end
			-- chạy sau camera Roblox: ghi đè hướng, camera frame sau đọc lại hướng này làm gốc
			if camera.CFrame.Rotation ~= rotation then
				camera.CFrame = CFrame.new(camera.CFrame.Position) * rotation
			end
			if not free and os.clock() >= holdUntil then
				heldRotation = nil
				holdUntil = 0
				UserInputService.MouseDeltaSensitivity = savedSensitivity :: number
				savedSensitivity = nil
			end
		end
	end)
end

return Cursor