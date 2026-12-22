--!strict
-- Khớp của bé gái khóc: từ một tư thế (Defs/CryGirlDefs) tính CFrame từng khớp trong hệ của bé (+Z là phía trước).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CryGirlDefs = require(ReplicatedStorage.Shared.Defs.CryGirlDefs)

type Pose = CryGirlDefs.Pose

-- Cử động thêm trên tư thế: Sob nấc theo nhịp khóc, Jerk giật đầu, Flail quờ tay (radian)
export type Motion = { Sob: number, Jerk: number, FlailL: number, FlailR: number }

local CryGirlRig = {}

CryGirlRig.Still = table.freeze({ Sob = 0, Jerk = 0, FlailL = 0, FlailR = 0 }) :: Motion

function CryGirlRig.Blend(from: Pose, to: Pose, alpha: number): Pose
	local out: { [string]: number } = {}
	for key, value in to :: any do
		local start = (from :: any)[key]
		out[key] = start + (value - start) * alpha
	end
	return out :: any
end

function CryGirlRig.Joints(pose: Pose, motion: Motion): { [string]: CFrame }
	local joints: { [string]: CFrame } = {}
	local hips = CFrame.new(0, pose.Y, pose.Z)
	local torso = hips * CFrame.Angles(pose.Torso + motion.Sob, 0, 0)
	joints.Hips = hips
	joints.Torso = torso
	joints.Head = torso
		* CFrame.new(0, 1.22, 0)
		* CFrame.Angles(pose.Head + motion.Sob * 1.5 + motion.Jerk * 0.5, motion.Jerk * 0.9, pose.Tilt + motion.Jerk * 1.6)
	for _, side in { -1, 1 } do
		local tag = if side < 0 then "L" else "R"
		local flail = if side < 0 then motion.FlailL else motion.FlailR
		local arm = torso * CFrame.new(side * 0.55, 1, 0) * CFrame.Angles(pose.Arm + flail, 0, -side * pose.ArmIn)
		joints["Arm" .. tag] = arm
		joints["Fore" .. tag] = arm * CFrame.new(0, -0.6, 0) * CFrame.Angles(pose.Elbow, 0, -side * pose.ElbowIn)
		local leg = hips * CFrame.new(side * 0.23, 0, 0) * CFrame.Angles(if side < 0 then pose.LegL else pose.LegR, 0, 0)
		joints["Leg" .. tag] = leg
		joints["Shin" .. tag] = leg * CFrame.new(0, -0.75, 0) * CFrame.Angles(if side < 0 then pose.KneeL else pose.KneeR, 0, 0)
	end
	return joints
end

return CryGirlRig
