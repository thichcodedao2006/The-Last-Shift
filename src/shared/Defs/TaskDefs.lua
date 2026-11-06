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

-- Mẫu task theo "Kế hoạch random task" (03/11): mỗi đêm server bốc mẫu, rồi bốc một toà trong Buildings.
-- Steps: số vật phải làm ở từng bước (vd Dọn lớp: 4 cửa sổ → 2 bảng → 2 công tắc). Main = false là task phụ.
-- TaskService dùng để ghi bản tóm tắt cho HUD; phần bốc theo seed và nối TaskNode làm sau.
export type Template = { Title: string, Main: boolean, Steps: { number }, Buildings: { string } }

local Templates: { [string]: Template } = {
	ThuChiaXe = { Title = "Thu chìa xe", Main = false, Steps = { 3, 1 }, Buildings = { "44" } },
	KhoaVoi = { Title = "Khoá vòi", Main = true, Steps = { 3 }, Buildings = { "37", "01" } },
	DonLop = { Title = "Dọn lớp", Main = true, Steps = { 4, 2, 2 }, Buildings = { "02", "10", "32" } },
	TatDenPha = { Title = "Tắt đèn pha", Main = false, Steps = { 1, 1 }, Buildings = { "43" } }, -- 26 chờ duyệt
	DongKhoi = { Title = "Đóng khối nhà", Main = true, Steps = { 4, 2 }, Buildings = { "01" } }, -- 10, 01 Tây chờ duyệt
	CatHoSo = { Title = "Cất hồ sơ", Main = true, Steps = { 1, 2, 1, 1 }, Buildings = { "07", "10", "12", "30" } },
	TatLoa = { Title = "Tắt loa", Main = true, Steps = { 1, 1, 1, 1, 1 }, Buildings = { "12" } },
}

-- Mẫu được phép bốc theo đêm (Đêm 2–3 chưa thiết kế bước)
local NightTemplates: { [number]: { string } } = {
	[1] = { "ThuChiaXe", "KhoaVoi", "DonLop", "TatDenPha", "DongKhoi", "CatHoSo", "TatLoa" },
	[2] = {},
	[3] = {},
}

-- Tên toà hiện trên HUD, tra theo mã toà (Attribute Building). Toà chưa có tên thì HUD ghi "Toà <mã>"
local Buildings: { [string]: string } = {
	["01"] = "Dãy nhà 01",
	["02"] = "Nhà học nhỏ 02",
	["07"] = "Văn phòng GV 07",
	["12"] = "Hội trường 12",
	["17"] = "KTX B 17",
	["21"] = "Nhà ăn 21",
	["24"] = "Trạm điện 24",
	["26"] = "Sân tập trung 26",
	["27"] = "Nhà kho 27",
	["30"] = "Kho quân trang 30",
	["31"] = "Nhà công vụ 31",
	["33"] = "Căng tin 33",
	["37"] = "Nhà vệ sinh 37",
	["41"] = "Nhà bảo vệ 41",
	["42"] = "Trạm gác 42",
	["43"] = "Sân ném 43",
	["44"] = "Bãi xe 44",
}

return deepFreeze({
	Tasks = Tasks,
	ByNight = ByNight,
	Templates = Templates,
	NightTemplates = NightTemplates,
	Buildings = Buildings,
})