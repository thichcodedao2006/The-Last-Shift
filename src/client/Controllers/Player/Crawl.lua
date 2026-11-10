--!strict
-- Người có State = "Downed" thì xoay khớp gốc (Root của LowerTorso ở R15, RootJoint ở R6)
-- cho thân ngả sấp ra trước, hạ sát sàn. Animator chỉ ghi Transform nên không đè lên C0.
-- Sửa C0 trên client không replicate: mỗi client tự áp cho mọi người đang Downed
-- (cùng đọc Attribute State nên ai cũng thấy như nhau).
-- HumanoidRootPart (hitbox) vẫn đứng nguyên: quái, tầm "Cứu", va chạm không đổi.
-- Camera hạ thấp và ẩn thân của mình do Controllers/Player/Camera lo.
-- Có animation bò thì thay file này bằng việc phát animation trên character của mình.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local LIE_SECONDS = 0.35 -- thời gian ngã xuống / đứng dậy
local BODY_HEIGHT = 0.6  -- tâm thân cách sàn bao nhiêu stud khi nằm (thân R15 dày khoảng 1)
local R6_LEG_HEIGHT = 2  -- R6 không dùng HipHeight: gốc cách sàn = nửa HumanoidRootPart + chân

type Pose = {
	character: Model,
	joint: Motor6D,
	base: CFrame,  -- C0 gốc lúc đứng, trả lại khi đứng dậy
	lie: CFrame,   -- C0 lúc nằm hẳn
	alpha: number, -- 0 đứng, 1 nằm
}

local Crawl = {}

local poses: { [Player]: Pose } = {}

local function rootJointOf(character: Model): Motor6D?
	local lower = character:FindFirstChild("LowerTorso")
	local r15 = if lower then lower:FindFirstChild("Root") else nil
	if r15 and r15:IsA("Motor6D") then
		return r15
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local r6 = if root then root:FindFirstChild("RootJoint") else nil
	if r6 and r6:IsA("Motor6D") then
		return r6
	end
	return nil
end

-- Dời gốc xuống gần sàn rồi xoay -90° quanh trục X: đầu ra trước, lưng lên trên
local function lieOf(character: Model, base: CFrame): CFrame?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or root == nil or not root:IsA("BasePart") then
		return nil
	end
	local toGround = if humanoid.RigType == Enum.HumanoidRigType.R15
		then humanoid.HipHeight + root.Size.Y / 2
		else root.Size.Y / 2 + R6_LEG_HEIGHT
	local drop = math.max(toGround - BODY_HEIGHT, 0)
	return CFrame.new(0, -drop, 0) * CFrame.Angles(-math.pi / 2, 0, 0) * base
end

local function ease(t: number): number
	return t * t * (3 - 2 * t)
end

-- Trả khớp về dáng đứng và quên người này
local function release(p: Player)
	local pose = poses[p]
	if pose == nil then
		return
	end
	poses[p] = nil
	if pose.joint.Parent then
		pose.joint.C0 = pose.base
	end
end

local function newPose(p: Player, character: Model): Pose?
	local joint = rootJointOf(character)
	if joint == nil then
		return nil -- chưa tải xong hoặc đã stream ra xa
	end
	local base = joint.C0
	local lie = lieOf(character, base)
	if lie == nil then
		return nil
	end
	local pose: Pose = { character = character, joint = joint, base = base, lie = lie, alpha = 0 }
	poses[p] = pose
	return pose
end

local function update(dt: number)
	local step = dt / LIE_SECONDS
	for _, p in Players:GetPlayers() do
		local character = p.Character
		local downed = p:GetAttribute("State") == "Downed"

		local pose = poses[p]
		-- Nhân vật đổi, hoặc khớp bị stream ra / xóa: bỏ dáng cũ
		if pose and (pose.character ~= character or not pose.joint:IsDescendantOf(workspace)) then
			release(p)
			pose = nil
		end
		if pose == nil then
			if not downed or character == nil then
				continue
			end
			pose = newPose(p, character)
			if pose == nil then
				continue
			end
		end

		local current = pose :: Pose
		local target = if downed then 1 else 0
		current.alpha = if target > current.alpha
			then math.min(target, current.alpha + step)
			else math.max(target, current.alpha - step)
		current.joint.C0 = current.base:Lerp(current.lie, ease(current.alpha))
		if current.alpha == 0 and not downed then
			release(p)
		end
	end
end

function Crawl.Start()
	Players.PlayerRemoving:Connect(release)
	RunService.RenderStepped:Connect(update)
end

return Crawl