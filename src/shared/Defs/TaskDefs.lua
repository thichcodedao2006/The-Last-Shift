--!strict
-- Task ghép từ các loại bước dùng lại (Roadmap 4.1).
-- 2 task mẫu theo GDD 4.3; tên node và số giây là giả định, Design thay khi chốt task Đêm 1.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local deepFreeze = require(ReplicatedStorage.Shared.Util.DeepFreeze)

export type StepType = "Pickup" | "Deliver" | "Hold" | "Repeat" | "Minigame" | "Search"

export type Step = {
	Type: StepType,
	Node: string?,         -- một TaskNode cụ thể (Builder đặt tên theo World Contract)
	Tag: string?,          -- hoặc một tag phủ nhiều điểm (dùng cho Repeat)
	Item: string?,         -- vật lấy hoặc mang
	Count: number?,        -- số điểm phải làm (Repeat)
	Duration: number?,     -- số giây giữ E, trước hệ số Mario
	Noise: number?,        -- bán kính tiếng ồn khi làm bước này
	RequiresKey: string?,  -- phải đang cầm vật này mới làm được
	NoSprint: boolean?,    -- đang mang vật thì không được chạy
}

export type TaskDef = {
	Kind: "Chain" | "Loose",
	Zone: number,
	Building: string,
	Steps: { Step },
}

local Tasks: { [string]: TaskDef } = {
	SuaOngNuoc = {
		Kind = "Chain", Zone = 2, Building = "16",
		Steps = {
			{ Type = "Pickup",  Node = "PhongTruc_Chia", Item = "ChiaKho" },
			{ Type = "Hold",    Node = "Kho_Cua",        RequiresKey = "ChiaKho", Duration = 25 },
			{ Type = "Pickup",  Node = "Kho_DungCu",     Item = "DungCu" },
			{ Type = "Deliver", Node = "Tang2_OngNuoc",  Item = "DungCu", NoSprint = true },
			{ Type = "Hold",    Node = "Tang2_Van",      Duration = 30, Noise = Config.Noise.TaskStep },
		},
	},
	DongCuaSo = {
		Kind = "Loose", Zone = 1, Building = "02",
		Steps = {
			{ Type = "Repeat", Tag = "CuaSo_02", Count = 6, Duration = 4 },
		},
	},
}

-- Task từng đêm, sắp từ dễ tới khó (Roadmap C3). Đêm 1 đủ 7 task khi Design chốt (câu hỏi 2)
local ByNight: { [number]: { string } } = {
	[1] = { "DongCuaSo", "SuaOngNuoc" },
	[2] = {},
	[3] = {},
}

return deepFreeze({ Tasks = Tasks, ByNight = ByNight })