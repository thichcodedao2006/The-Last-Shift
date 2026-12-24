--!strict
-- Controllers/Player/HandPose (cụm K3 Người chơi, phía client) · giơ tay cầm đèn và cầm đồ (Nam 16/12)
-- Tay trái giơ đèn pin (Attribute CamDenPin trên character, server Services/Player/HeldFlashlight).
-- Tay phải giơ món đang chọn (Attribute HeldItem trên character, server ItemService): bấm 1 / 2 thì giơ lên,
-- dùng hết, thả hay bỏ chọn thì hạ xuống.
-- Chưa có anim cầm tay trái nên đặt thẳng Transform của khớp mỗi khung, SAU khi Animate mặc định chạy (Stepped).
-- Khớp tay là Motor6D hoặc AnimationConstraint (rig mới sau ApplyDescription của MacDongPhuc), cả hai đều có Transform.
-- tư thế lấy từ anim CamDenPin (HoatAnhNguoiChoi, tay phải: vai 52–55°, khuỷu 36–38°, cổ tay −8°), tay trái
-- là bản soi gương. Chạy cho MỌI nhân vật trên client này nên ai cũng thấy người khác giơ tay.
-- Nhường khi: nhân vật không ở State Alive (trốn, nằm bò, chết) hoặc đang phát anim ưu tiên Action2 trở lên
-- (ném đồ, cứu người, bị tóm...): tay hạ về anim gốc.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local HandPose = {}

local LOOK = {
	Shoulder = { 52, 55 }, -- độ, giơ cánh tay ra trước; thở nhẹ giữa hai mốc
	ShoulderOut = 6,       -- độ, khép cánh tay vào thân
	Elbow = { 38, 36 },    -- độ, gập khuỷu
	Wrist = -8,            -- độ
	BreathSeconds = 3.2,   -- một vòng thở (như anim CamDenPin)
	RaiseSeconds = 0.15,   -- giơ lên
	LowerSeconds = 0.25,   -- hạ xuống
}

type Side = { shoulder: string, elbow: string, wrist: string, upper: string, lower: string, hand: string, sign: number }
local LEFT: Side = {
	shoulder = "LeftShoulder", elbow = "LeftElbow", wrist = "LeftWrist",
	upper = "LeftUpperArm", lower = "LeftLowerArm", hand = "LeftHand", sign = 1,
}
local RIGHT: Side = {
	shoulder = "RightShoulder", elbow = "RightElbow", wrist = "RightWrist",
	upper = "RightUpperArm", lower = "RightLowerArm", hand = "RightHand", sign = -1,
}

type Blend = { left: number, right: number }
local blends: { [Model]: Blend } = {}

local function motor(character: Model, partName: string, motorName: string): any
	local part = character:FindFirstChild(partName)
	local m = part and part:FindFirstChild(motorName)
	return if m and (m:IsA("Motor6D") or m:IsA("AnimationConstraint")) then m else nil
end

local function pose(character: Model, side: Side, alpha: number, breath: number)
	if alpha <= 0 then
		return
	end
	local rad = math.rad
	local shoulderX = LOOK.Shoulder[1] + (LOOK.Shoulder[2] - LOOK.Shoulder[1]) * breath
	local elbowX = LOOK.Elbow[1] + (LOOK.Elbow[2] - LOOK.Elbow[1]) * breath
	local targets = {
		{ motor(character, side.upper, side.shoulder), CFrame.fromEulerAnglesXYZ(rad(shoulderX), 0, rad(LOOK.ShoulderOut * side.sign)) },
		{ motor(character, side.lower, side.elbow), CFrame.fromEulerAnglesXYZ(rad(elbowX), 0, 0) },
		{ motor(character, side.hand, side.wrist), CFrame.fromEulerAnglesXYZ(rad(LOOK.Wrist), 0, 0) },
	}
	for _, t in targets do
		local m = t[1] :: any
		if m then
			m.Transform = if alpha >= 1 then t[2] else m.Transform:Lerp(t[2], alpha)
		end
	end
end

-- Đang phát anim hành động (Action2 trở lên, không tính Core) thì nhường
local function busyAnimating(character: Model): boolean
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if animator == nil then
		return false
	end
	for _, track in animator:GetPlayingAnimationTracks() do
		local priority = track.Priority
		if priority ~= Enum.AnimationPriority.Core and priority.Value >= Enum.AnimationPriority.Action2.Value and track.WeightCurrent > 0.1 then
			return true
		end
	end
	return false
end

local function approach(current: number, target: number, dt: number): number
	local seconds = if target > current then LOOK.RaiseSeconds else LOOK.LowerSeconds
	local step = dt / math.max(seconds, 1e-3)
	return if target > current then math.min(target, current + step) else math.max(target, current - step)
end

function HandPose.Start()
	RunService.Stepped:Connect(function(_time: number, dt: number)
		local breath = (math.sin(os.clock() * 2 * math.pi / LOOK.BreathSeconds) + 1) / 2
		local seen: { [Model]: boolean } = {}
		for _, p in Players:GetPlayers() do
			local character = p.Character
			if character == nil or character.Parent == nil then
				continue
			end
			seen[character] = true
			local state = p:GetAttribute("State")
			local free = (state == nil or state == "Alive") and not busyAnimating(character)
			local wantLeft = free and character:GetAttribute("CamDenPin") == true
			local wantRight = free and (character:GetAttribute("HeldItem") ~= nil or p:GetAttribute("CarryBall") == true)
			local b = blends[character]
			if b == nil then
				b = { left = 0, right = 0 }
				blends[character] = b
			end
			b.left = approach(b.left, if wantLeft then 1 else 0, dt)
			b.right = approach(b.right, if wantRight then 1 else 0, dt)
			pose(character, LEFT, b.left, breath)
			pose(character, RIGHT, b.right, breath)
		end
		for character in blends do
			if not seen[character] then
				blends[character] = nil
			end
		end
	end)
end

return HandPose
