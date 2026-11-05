--!strict
-- Mẫu task (Kế hoạch random task, 03/11). Task không gắn cố định vào toà:
--   - Mẫu (MauTask) là cách làm: gồm những bước nào, mỗi bước loại gì. Khai báo ở file này.
--   - Nhóm ứng viên (Nhom, ví dụ KhoaVoi_37) là một chỗ cụ thể trên map đủ vật để làm hết các bước.
--     Builder đặt TaskNode mang MauTask, Nhom, Dem, Step, ItemIndex, Kieu, HoldGiay, ChonNgauNhien,
--     KeyId, On, Building, Zone (World Contract). Nhom = "*" là bước chung ở nhà bảo vệ 41.
--   - Đầu đêm TaskPicker bốc nhóm theo seed và quota (Config.Task), TaskService bật node được bốc.
-- Số giây giữ E, bước ồn, chìa của cửa nằm trên node (HoldGiay hoặc NenGiay, On/NoiseRadius, KeyId).
-- Bước mini game (Kieu MG1…MG7) chưa có mini game: tạm giữ E Config.Task.MinigamePlaceholderSeconds giây.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local deepFreeze = require(ReplicatedStorage.Shared.Util.DeepFreeze)

-- Pickup: lấy vật mang theo · Deliver: giao vật đang mang · Hold: giữ E ở một chỗ
-- Repeat: làm mọi node được bốc của bước (thứ tự nào cũng được)
export type StepType = "Pickup" | "Deliver" | "Hold" | "Repeat"

export type Step = {
	Type: StepType,
	Text: string,           -- chữ dự phòng khi node không có ActionText
	Item: string?,          -- Pickup: vật lấy được · Deliver: vật phải mang tới
	TakesKey: boolean?,     -- Pickup: lấy chìa của nhóm (KeyId trên node cửa của nhóm)
	NeedsKey: boolean?,     -- phải đang mang chìa của nhóm mới làm được
	NoSprint: boolean?,     -- Deliver: đang mang Item thì không được chạy
}

export type TaskTemplate = {
	Name: string,              -- tên task, HUD ghép thêm toà: "Khoá vòi · Toà 37"
	Kind: "Chain" | "Loose",   -- Chuỗi: mở từng bước · Riêng lẻ: mở mọi bước cùng lúc
	Side: boolean?,            -- task phụ (ngoài trời); quota chia chính/phụ
	Steps: { Step },           -- chỉ số = Step trên node
}

local Tasks: { [string]: TaskTemplate } = {
	ThuChiaXe = {
		Name = "Thu chìa xe",
		Kind = "Chain",
		Side = true,
		Steps = {
			{ Type = "Pickup", Text = "Rút chìa xe", Item = "ChiaXe" },
			{ Type = "Deliver", Text = "Treo chìa lên móc", Item = "ChiaXe" },
		},
	},
	KhoaVoi = {
		Name = "Khoá vòi nước rỉ",
		Kind = "Loose",
		Steps = {
			{ Type = "Repeat", Text = "Khoá vòi" },
		},
	},
	DonLop = {
		Name = "Dọn lớp học",
		Kind = "Loose",
		Steps = {
			{ Type = "Repeat", Text = "Đóng cửa sổ" },
			{ Type = "Repeat", Text = "Xoá bảng" },
			{ Type = "Repeat", Text = "Tắt đèn" },
		},
	},
	TatDenPha = {
		Name = "Tắt đèn pha",
		Kind = "Chain",
		Side = true,
		Steps = {
			{ Type = "Hold", Text = "Mở hộp điện" },
			{ Type = "Hold", Text = "Kéo cầu dao" },
		},
	},
	DongKhoi = {
		Name = "Đóng khối nhà",
		Kind = "Loose",
		Steps = {
			{ Type = "Repeat", Text = "Đóng và khoá cửa lớp" },
			{ Type = "Repeat", Text = "Thay bình chữa cháy" },
		},
	},
	CatHoSo = {
		Name = "Cất hồ sơ",
		Kind = "Chain",
		Steps = {
			{ Type = "Pickup", Text = "Lấy chìa", TakesKey = true },
			{ Type = "Pickup", Text = "Gom hồ sơ", Item = "HoSo" },
			{ Type = "Deliver", Text = "Xếp hồ sơ", Item = "HoSo", NoSprint = true },
			{ Type = "Hold", Text = "Khoá cửa", NeedsKey = true },
		},
	},
	TatLoa = {
		Name = "Tắt loa hội trường",
		Kind = "Chain",
		Steps = {
			{ Type = "Pickup", Text = "Lấy chìa phòng máy", TakesKey = true },
			{ Type = "Hold", Text = "Mở phòng máy", NeedsKey = true },
			{ Type = "Hold", Text = "Tắt tủ loa" },
			{ Type = "Hold", Text = "Thu micro" },
			{ Type = "Hold", Text = "Khoá cửa chính", NeedsKey = true },
		},
	},
}

-- Nhóm "làm quen" Đêm 1: luôn bốc 1 nhóm trong danh sách này, gần nhà bảo vệ 41
local Warmup: { string } = { "ThuChiaXe_44", "KhoaVoi_37" }

return deepFreeze({ Tasks = Tasks, Warmup = Warmup })
