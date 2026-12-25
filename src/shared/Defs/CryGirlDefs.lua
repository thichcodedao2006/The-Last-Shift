--!strict
-- Bé gái khóc (K5): bộ khớp và tư thế. Đơn vị stud, góc radian. Trong hệ của bé: +Z là phía trước, Y = 0 là sàn.
-- Dùng chung cho client Monsters/CryingGirlFx (cử động) và Tools/BuildCryGirl (dựng model, chải tóc theo từng tư thế).
export type Pose = {
	Y: number, -- độ cao hông
	Z: number, -- hông nhô tới trước
	Torso: number, -- gập thân
	Head: number, -- cúi đầu (âm: ngẩng)
	Tilt: number, -- nghiêng đầu
	Arm: number, -- nhấc tay
	ArmIn: number, -- khép tay vào trong
	Elbow: number,
	ElbowIn: number,
	LegL: number,
	LegR: number,
	KneeL: number,
	KneeR: number,
}
export type PoseName = "Cry" | "Quiet" | "Lunge"

local CryGirlDefs = {}

CryGirlDefs.ModelName = "CryGirl" -- trong ReplicatedStorage/ScareModels

CryGirlDefs.PoseNames = { "Cry", "Quiet", "Lunge" } :: { PoseName }

CryGirlDefs.Poses = {
	Cry = { Y = 0.3, Z = 0, Torso = 0.42, Head = 0.72, Tilt = 0, Arm = -1.2, ArmIn = -0.4, Elbow = -0.1, ElbowIn = 1.15, LegL = -2.25, LegR = -2.25, KneeL = 2.25, KneeR = 2.25 },
	Quiet = { Y = 0.3, Z = 0, Torso = 0.22, Head = -0.12, Tilt = 0.2, Arm = -1.15, ArmIn = 0.05, Elbow = -0.1, ElbowIn = 1.15, LegL = -2.25, LegR = -2.25, KneeL = 2.25, KneeR = 2.25 },
	Lunge = { Y = 1.62, Z = 0, Torso = 0.62, Head = -0.55, Tilt = -0.3, Arm = -2.35, ArmIn = -0.16, Elbow = -0.35, ElbowIn = 0.5, LegL = 0.75, LegR = -0.18, KneeL = 0.5, KneeR = 0.4 },
} :: { [PoseName]: Pose }

-- Nhóm part hiện ở từng tư thế (Attribute Show trên part); part không có Show thì luôn hiện
CryGirlDefs.Shows = {
	Cry = { Sit = true, Veil = true, FaceShut = true },
	Quiet = { Sit = true, FaceShut = true },
	Lunge = { Stand = true, FaceWide = true },
} :: { [PoseName]: { [string]: boolean } }

-- Tóc bị gió hất ra sau (Sweep) và mức tóc phủ kín mặt (Bow, 0–1) lúc chải cho từng tư thế
CryGirlDefs.HairSweep = { Cry = 0, Quiet = 0, Lunge = 1.1 } :: { [PoseName]: number }
CryGirlDefs.HairBow = { Cry = 0.9, Quiet = 0, Lunge = 0 } :: { [PoseName]: number }

return CryGirlDefs
