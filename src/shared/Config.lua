--!strict
-- Mọi con số cân bằng của game (GDD mục 4). Chỉ đọc: service không được ghi vào Config.
-- Quy ước tên: thời gian ghi đơn vị trong tên (Seconds, Minutes), tốc độ là stud/giây.
local Config = {}

Config.GameName = "The Last Shift"

Config.Clock = {
	RealMinutes = 34,             -- 0h → 6h mất 34 phút thật nếu không ai làm task
	GameMinutes = 360,            -- 0h → 6h = 360 phút game
	FastForwardMultiplier = 4,    -- xong hết task thì đồng hồ chạy ×4
	LockAtMinute = 300,           -- khóa ở 5h nếu thiếu task tối thiểu
	AlarmAfterLockSeconds = 240,  -- khóa quá 4 phút thì Báo động
	GateOpenSeconds = 90,         -- 6h mở cổng 90 giây
	-- Mốc sự kiện bắt buộc theo đêm (phút game): điểm danh 3h đêm 2, còi tập hợp 4h30 đêm 3 (GDD 4.5)
	MarksByNight = { [2] = { 180 }, [3] = { 270 } },
	NormalSpeedBeforeMarkMinutes = 30, -- đang ×4 thì về tốc độ thường 30 phút game trước mốc
}

Config.Task = {
	MinutesPerTask = 18,          -- mỗi task xong cộng 18 phút game
	-- Task tối thiểu theo đêm rồi theo số người 1–4 (Kế hoạch random task: một mình 4, nhóm 5)
	MinByNight = {
		[1] = { 4, 5, 5, 5 },
		[2] = { 4, 5, 5, 5 },
		[3] = { 4, 5, 5, 5 },
	},
	-- Tổng số task bốc theo đêm rồi theo số người 1–4 (GDD v1.0 mục 3.2), chốt lúc bắt đầu đêm.
	-- Bốc đủ QuotaByNight trước rồi bỏ ngẫu nhiên task không cố định (RulesByNight.Fixed) cho tới con số này.
	-- Đêm không có ở đây thì giữ đủ quota
	CountByNight = {
		[1] = { 4, 5, 6, 7 },
		[2] = { 4, 6, 7, 8 },
		[3] = { 4, 6, 7, 8 },
	} :: { [number]: { number } },
	-- Số task bốc mỗi đêm theo khu 1–3: { chính, phụ }. Đêm 1 bỏ Khu 3, thêm 1 chính ở Khu 2 (Nhóm task Đêm 1, 09/11); Đêm 2–3 là đề xuất (8 task)
	QuotaByNight = {
		[1] = { { 3, 1 }, { 2, 1 }, { 0, 0 } },
		[2] = { { 2, 1 }, { 2, 1 }, { 2, 0 } },
		[3] = { { 1, 1 }, { 2, 1 }, { 3, 0 } },
	},
	-- Luật bốc riêng từng đêm (Nhóm task Đêm 1, 09/11). Đêm không có ở đây thì chỉ bốc theo quota
	RulesByNight = {
		[1] = {
			Fixed = { "ThuChiaXe_44", "TatLoa_12" }, -- luôn bốc, trừ vào suất của khu chứa nhóm
			Zones = { 1, 2 },                       -- chỉ bốc và lấy bù trong các khu này
			AllowRepeat = false,                    -- mỗi mẫu đúng 1 lần
			-- Chỉ bốc trong các nhóm này, kể cả khi node trên map còn ghi Dem = 1 (bảng "Được bốc ở Đêm 1").
			-- Nhóm chưa có node trên map thì tự bỏ qua. Để dành Đêm 2–3: KhoaVoi_17, KhoaVoi_33, DonLop_32,
			-- TatDenPha_26, DongKhoi_10, DongKhoi_01Tay, CatHoSo_12, CatHoSo_30
			Groups = {
				"ThuChiaXe_44",
				"KhoaVoi_37", "KhoaVoi_01", "KhoaVoi_16",
				"DonLop_02", "DonLop_10", "DonLop_11",
				"TatDenPha_43", "TatDenPha_KTX",
				"DongKhoi_01Dong", "DongKhoi_07",
				"CatHoSo_07", "CatHoSo_10", "CatHoSo_01",
				"TatLoa_12",
			},
		},
		[2] = {
			Fixed = { "DoRadio_21", "KiemKe_27", "KhoaVoi_17", "SoatHoSo_30", "DonPhong_25" },
			Zones = { 2, 3 },
			AllowRepeat = false,
			-- Chỉ bốc trong danh sách này: node Đêm 1 đang ghi Dem = "1,2,3" nên thiếu dòng này sẽ lẫn task Đêm 1.
			-- Gộp task từ cả hai nhánh: KhoaVoi_17, SoatHoSo_30 và DonPhong_25.
			Groups = { "DoRadio_21", "KiemKe_27", "KhoaVoi_17", "SoatHoSo_30", "DonPhong_25" },
		},
	} :: { [number]: { Fixed: { string }?, Zones: { number }?, AllowRepeat: boolean?, Groups: { string }? } },
	TasksPerBuilding = { ["01"] = 2, ["12"] = 2 } :: { [string]: number }, -- toà khác tối đa 1 task mỗi đêm
	-- Ngân sách quãng đường (Nhóm task Đêm 1, 09/11): đường 41 → các nhóm → 41 lệch quá Tolerance so với bộ gốc
	-- thì bốc lại seed kế tiếp. Đêm không có ở ByNight thì không giới hạn
	Route = {
		MaxTries = 20,
		ByNight = {
			[1] = {
				Base = { "ThuChiaXe_44", "KhoaVoi_37", "DonLop_02", "TatDenPha_43", "DongKhoi_01Dong", "CatHoSo_07", "TatLoa_12" },
				Tolerance = 0.15,
			},
		} :: { [number]: { Base: { string }, Tolerance: number } },
	},
	MinigamePlaceholderSeconds = 3, -- Minigame.Enabled = false: bước mini game (Kieu MG1…MG7) giữ E bấy nhiêu giây
	-- Mini game (Mini game Đêm 1, 02/11). Server từ chối kết quả "Done" đến sớm hơn MinSeconds kể từ lúc bắt đầu.
	-- MinSeconds lấy cận dưới thời gian chơi của từng loại. Loại không có ở đây thì giữ E như thường
	Minigame = {
		Enabled = true,
		MinSeconds = { MG1 = 2, MG3 = 3, MG4 = 4, MG5 = 3, MG6 = 8, MG7 = 7, MG8 = 1.5, MG9 = 2, MG10 = 4, MG11 = 3, MG12 = 3, MGCN = 6 } :: { [string]: number },
		MaxSeconds = 45,     -- chơi quá bấy nhiêu giây mà chưa báo kết quả thì huỷ, để không ai giữ node mãi
		-- MGCN: Canh nhịp chơi thật (MinigameUI/Rhythm), node đặt Kieu = "MGCN". Nhanh nhất NenGiay / hệ số cao nhất
		-- (20 / 2,5 = 8 giây), lấy cận dưới 6. Node Kieu = "CanhNhip" vẫn là giữ E như cũ.
		MonsterRadius = 25,  -- quái vào trong bấy nhiêu stud thì mini game tự đóng; bước đã xong vẫn giữ
	},
		-- Màu thẻ chìa xe (MG4) theo thứ tự chìa; tủ chìa 41 tô chìa đã treo cùng màu (KeyRackService)
	KeyColors = {
		Color3.fromRGB(214, 72, 60), Color3.fromRGB(64, 128, 214), Color3.fromRGB(232, 190, 60),
		Color3.fromRGB(80, 170, 100), Color3.fromRGB(200, 110, 190),