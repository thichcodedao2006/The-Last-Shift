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
	-- Mốc sự kiện bắt buộc theo đêm (phút game): điểm danh 3h đêm 2 (GDD 4.5). Game chỉ còn 2 đêm (14/12)
	MarksByNight = { [2] = { 180 } },
	NormalSpeedBeforeMarkMinutes = 30, -- đang ×4 thì về tốc độ thường 30 phút game trước mốc
	-- (Thành 17/12) Xong task cuối thì đồng hồ nhảy thẳng tới phút này (đã qua thì giữ nguyên). Đêm 1: 5h = bắt đầu
	-- chạy về nhà an toàn (Config.Night.RunHomeMinute)
	-- Đêm 2 (Tiến 19/12): xong hết task nhảy 5h30 = mở tập hợp đánh boss (Config.Night.BossByNight)
	JumpOnAllDoneByNight = { [1] = 300, [2] = 330 } :: { [number]: number },
}

Config.Task = {
	MinutesPerTask = 18,          -- mỗi task xong cộng 18 phút game
	-- Task tối thiểu theo đêm rồi theo số người 1–4 (Kế hoạch random task: một mình 4, nhóm 5)
	MinByNight = {
		[1] = { 4, 5, 5, 5 },
		[2] = { 4, 5, 5, 5 },
	},
	-- Tổng số task bốc theo đêm rồi theo số người 1–4 (GDD v1.0 mục 3.2), chốt lúc bắt đầu đêm.
	-- Bốc đủ QuotaByNight trước rồi bỏ ngẫu nhiên task không cố định (RulesByNight.Fixed) cho tới con số này.
	-- Đêm không có ở đây thì giữ đủ quota
	-- Phân công 17/12: 1/2/3/4 người = 4/7/9/11 task, cả hai đêm
	CountByNight = {
		[1] = { 4, 7, 9, 11 },
		[2] = { 4, 7, 9, 11 },
	} :: { [number]: { number } },
	-- Số task bốc mỗi đêm theo khu 1–3: { chính, phụ }. Đêm 1 bỏ Khu 3, thêm 1 chính ở Khu 2 (Nhóm task Đêm 1, 09/11); Đêm 2–3 là đề xuất (8 task)
	-- Đủ 11 suất cho 4 người (20/12). Đêm 1: Khu 1 có 6 nhóm chính dùng được (giới hạn mỗi toà) + 2 phụ, Khu 2 có 3.
	-- Đêm 2 không về Khu 1 (14/12): Khu 2 có 5 nhóm chính, Khu 3 có 5 chính + 1 phụ (LauBia_36)
	QuotaByNight = {
		[1] = { { 6, 2 }, { 3, 0 }, { 0, 0 } },
		[2] = { { 0, 0 }, { 5, 0 }, { 5, 1 } },
	},
	-- Luật bốc riêng từng đêm (Nhóm task Đêm 1, 09/11). Đêm không có ở đây thì chỉ bốc theo quota
	RulesByNight = {
		[1] = {
			-- Luôn bốc, trừ vào suất của khu chứa nhóm. (Tiến 25/12) 02 và 07 là hai task có manh mối cốt truyện;
			-- bỏ ThuChiaXe_44 khỏi đây để chơi một mình vẫn còn một task ngẫu nhiên
			Fixed = { "TatLoa_12", "DonLop_02", "CatHoSo_07" },
			Zones = { 1, 2 },                       -- chỉ bốc và lấy bù trong các khu này
			AllowRepeat = true,                     -- thiếu nhóm thì cho lặp mẫu (20/12: cần đủ 11 task cho 4 người)
			-- Chỉ bốc trong các nhóm này, kể cả khi node trên map còn ghi Dem = 1 (bảng "Được bốc ở Đêm 1").
			-- Nhóm chưa có node trên map thì tự bỏ qua. Để dành Đêm 2: KhoaVoi_17, KhoaVoi_33, DonLop_32,
			-- TatDenPha_26, DongKhoi_10, DongKhoi_01Tay, CatHoSo_30
			Groups = {
				"ThuChiaXe_44",
				"KhoaVoi_37", "KhoaVoi_01", "KhoaVoi_16",
				"DonLop_02", "DonLop_10", "DonLop_11",
				"TatDenPha_43", "TatDenPha_KTX",
				"DongKhoi_01Dong", "DongKhoi_07",
				"CatHoSo_07", "CatHoSo_10", "CatHoSo_01", "CatHoSo_12",
				"TatLoa_12",
			},
		},
		[2] = {
			-- 20/12: bỏ KhoaVoi_17 khỏi Fixed để chơi một mình còn 4 task (hai cặp luồng DoRadio → KiemKe,
			-- SoatHoSo → DonPhong vẫn luôn bốc); từ 2 người trở lên vẫn thường được bốc
			Fixed = { "DoRadio_21", "KiemKe_27", "SoatHoSo_30", "DonPhong_25" },
			Zones = { 2, 3 },
			AllowRepeat = true, -- cần lặp mẫu TatQuat (16, 18, 28) để đủ 11 task
			-- Chỉ bốc trong danh sách này: node Đêm 1 đang ghi Dem = "1,2,3" nên thiếu dòng này sẽ lẫn task Đêm 1.
			-- Gộp task từ cả hai nhánh: KhoaVoi_17, SoatHoSo_30, DonPhong_25 và task thường khi có node
			Groups = {
				"DoRadio_21", "KiemKe_27", "KhoaVoi_17", "SoatHoSo_30", "DonPhong_25",
				"DonLop_32", "TatBep_21", "TatQuat_16", "TatQuat_18", "TatQuat_28", -- Tiến 14/12
				"LauBia_36", -- task phụ ngoài trời Khu 3 (15/12): lấy bù suất phụ khu 2
			},
		},
	} :: { [number]: { Fixed: { string }?, Zones: { number }?, AllowRepeat: boolean?, Groups: { string }? } },
	-- toà khác tối đa 1 task mỗi đêm. 21: Dò radio (luôn bốc Đêm 2) và Tắt bếp cùng toà
	TasksPerBuilding = { ["01"] = 2, ["12"] = 2, ["21"] = 2 } :: { [string]: number },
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
		MinSeconds = { MG1 = 2, MG3 = 3, MG4 = 4, MG5 = 3, MG6 = 8, MG7 = 7, MG8 = 1.5, MG9 = 2, MG10 = 4, MG11 = 3, MG12 = 3, MG13 = 3, MGCN = 6 } :: { [string]: number },
		MaxSeconds = 45,     -- chơi quá bấy nhiêu giây mà chưa báo kết quả thì huỷ, để không ai giữ node mãi
		-- MGCN: Canh nhịp chơi thật (MinigameUI/Rhythm), node đặt Kieu = "MGCN". Nhanh nhất NenGiay / hệ số cao nhất
		-- (20 / 2,5 = 8 giây), lấy cận dưới 6. Node Kieu = "CanhNhip" vẫn là giữ E như cũ.
		-- MG13: Sửa tủ điện (MinigameUI/Repair): gạt 5 cần + bấm khớp 3 vòng; nhanh nhất cỡ 3 giây.
		MonsterRadius = 25,  -- quái vào trong bấy nhiêu stud thì mini game tự đóng; bước đã xong vẫn giữ
	},
		-- Màu thẻ chìa xe (MG4) theo thứ tự chìa; tủ chìa 41 tô chìa đã treo cùng màu (KeyRackService)
	KeyColors = {
		Color3.fromRGB(214, 72, 60), Color3.fromRGB(64, 128, 214), Color3.fromRGB(232, 190, 60),
		Color3.fromRGB(80, 170, 100), Color3.fromRGB(200, 110, 190),
	} :: { Color3 },
	MinigameMaxParts = 10, -- số phần tối đa một mini game được báo (Progress)
	DefaultHoldSeconds = 1,         -- node không ghi HoldGiay, NenGiay
}

Config.Sanity = {
	Max = 100,
	-- (Tiến 30/12) Trong ca thì cứ bấy nhiêu giây −1, dù chỗ sáng hay tối (trước: chỉ ở chỗ tối, tắt đèn, 25 giây).
	-- Mỗi phút −3. Task chỉ hồi +5 (cũ +15, một task bù mấy phút trừ nên sanity gần như luôn đầy).
	-- Ca 10 phút làm 3 task còn chừng 85, thêm một lần bị bắt và vài lần hù thì còn chừng 50
	DrainEverySeconds = 20,       -- ✻ (15 → 20, Tiến 30/12)
	LockerGraceSeconds = 20,      -- trong tủ quá 20 giây thì bắt đầu trừ
	LockerDrainPerSecond = 1,     -- tạm
	TaskFinisherGain = 5,         -- ✻ người làm bước cuối của task (15 → 5, Tiến 30/12)
	TaskHelperGain = 2,           -- ✻ người giúp (5 → 2, Tiến 30/12)
	SafeZoneGainEverySeconds = 3, -- khu an toàn: +1 mỗi 3 giây...
	SafeZoneCap = 70,             -- ...tới 70 thì dừng
	-- 4 mức: 70–100, 30–69, 1–29, 0. FX và Detection dùng chung
	Tiers = { High = 70, Mid = 30, Low = 1 },
	LowTierDetectionBonus = 0.25, -- dưới 30: dễ bị phát hiện hơn 25%
}

Config.Stamina = {
	WalkSpeed = 12,
	RunSpeed = 20,
	CrouchSpeed = 8,              -- tạm
	CrawlSpeed = 4,               -- nằm bò
	RunSeconds = 15,              -- chạy liên tục tối đa 15 giây
	RefillSeconds = 9,            -- hồi từ 0 lên đầy mất 9 giây
	MaxRunBoost = 1.35,           -- trần tăng tốc lúc chạy, tính chung chỉ số nhân vật và đồ (Bảy Chọ dùng băng cổ chân)
}

-- Chỉ số riêng của từng nhân vật (GDD v1.0 mục 2.6, Tiến 30/12). Khoá trùng Defs/RoleDefs; chỉ số không ghi thì bằng 1.
-- RoleService.Stat đọc bảng này:
--   MaxSanity       × sanity tối đa (100)
--   RunSpeed        × tốc độ chạy (20)
--   StaminaDuration × số giây chạy liền (15)
--   StaminaRefill   × tốc độ hồi stamina
--   RestRatio       chạy cạn sức thì hồi tới phần này của thanh là chạy lại được (1 = phải hồi đầy)
--   RunNoise        × tầm quái nghe thấy lúc chạy
Config.Roles = {
	ThayCung = { MaxSanity = 1.25 },                            -- 125 sanity
	BayCho = { RunSpeed = 1.2, StaminaDuration = 0.6 },         -- chạy 24 stud/giây, chỉ được 9 giây
	Takudo = {                                                  -- quái nghe trong 15 stud thay vì 25, chạy được 18,75 giây
		RunNoise = 0.6, StaminaDuration = 1.25, StaminaRefill = 1.25,
		RestRatio = 0.15,                                       -- ✻ cạn thì thở chừng 1 giây rồi chạy tiếp
	},
	VuaSinhTon = {},                                            -- xem SelfSave
} :: { [string]: { [string]: number } }
-- Vua Sinh Tồn: bị quái bắt thì tự thoát, không nằm bò; dùng xong chờ CooldownSeconds mới có lại
Config.SelfSave = {
	Role = "VuaSinhTon",
	CooldownSeconds = 480,        -- 8 phút
	ImmuneSeconds = 5,            -- quái không bắt lại được trong bấy nhiêu giây
}

Config.Flashlight = {
	BatterySeconds = 240,         -- khoảng 4 phút dùng liên tục
	LowThreshold = 0.15,          -- dưới 15% thì nhấp nháy
	FlickSeconds = 1,             -- chập khi bắt đầu bị dí
	LookPerSecond = 10,           -- client gửi hướng nhìn khoảng 10 lần/giây
}

Config.Noise = {
	Walk = 0,
	Door = 20,
	Run = 25,
	TaskStep = 40,
	Bottle = 50,
	LevelDecaySeconds = 3,         -- tạm: NoiseLevel tự về 0 sau vài giây
	GroupMultiplier = 1,           -- chờ Design chốt (câu hỏi 1)
	LevelThresholds = {1, 25, 40}, -- Ngưỡng NoiseLevel tương ứng với 3 mốc bán kính
	GroupRadius = 10			   -- Bán kính tính đồng đội xung quanh
}

-- Đồ hỗ trợ (ItemService, GDD 2.6). Dữ liệu từng món (tên, model) ở Defs.Items
Config.Items = {
	Slots = 2,                    -- mỗi người mang tối đa 2 món; đèn pin không tính ô
	PickupHoldSeconds = 0,        -- bấm E là nhặt
	PickupRange = 8,              -- stud
	DropDistance = 3,             -- thả (G) cách trước mặt bấy nhiêu stud
	DropRayDepth = 12,            -- tia dò sàn khi thả, tính từ ngang hông
	SpawnRayDepth = 4,            -- điểm ItemSpawn: dò mặt bàn/sàn trong bấy nhiêu stud bên dưới
	-- Giá ở cửa hàng lobby (ShopService). Đồ mua bỏ vào túi mang theo, phát vào ô đồ lúc bắt đầu đêm (LoadoutService)
	Price = {
		ChaiThuyTinh = 60, PinDuPhong = 90, NuocTangLuc = 120, BangCoChan = 150,
		ChiaVanNang = 150, BangGac = 180, PhaoSang = 210, PhaoChuot = 360, -- ×3 so với bản cũ, khớp lương 40/task
	} :: { [string]: number },
	-- Tỉ lệ rơi theo món (đồ rơi đầu đêm): càng đắt càng hiếm. Món không ghi thì 1
	DropWeight = {
		ChaiThuyTinh = 6, PinDuPhong = 6, NuocTangLuc = 4, BangCoChan = 2,
		ChiaVanNang = 2, BangGac = 1.5, PhaoSang = 1, PhaoChuot = 0.5,
	} :: { [string]: number },
	-- Hàng test trước SpawnLocation (ItemSpawn có TamTest = true): chỉ chạy trong Studio, nhặt xong tự sinh lại.
	-- Tắt trước khi playtest thật để đồ chỉ rơi theo luật đêm.
	TestRow = false,
	TestRespawnSeconds = 3,
	-- Đồ rơi đầu đêm ở các điểm ItemSpawn (GDD 2.6): bốc theo seed, không rơi trong khu an toàn, bỏ điểm TamTest.
	-- ItemPool trên điểm ("NuocTangLuc:3,ChaiThuyTinh:1") là trọng số, chỉ tính món có trong DropByNight của đêm;
	-- điểm có Dem ("1,2,3") thì chỉ dùng ở các đêm đó. Đêm chưa ghi ở đây thì không rơi đồ.
	DropByNight = {
		[1] = { "PinDuPhong", "NuocTangLuc", "ChaiThuyTinh" }, -- Đêm 1 (bản demo): chỉ 3 món dễ dùng
		-- Đêm 2: thêm đồ khó; Pháo chuột chỉ bán ở lobby. Điểm rơi riêng Đêm 2: ItemSpawn_D2_* (Dem = "2") trên demo02
		[2] = { "PinDuPhong", "NuocTangLuc", "ChaiThuyTinh", "BangGac", "BangCoChan", "ChiaVanNang", "PhaoSang" },
	} :: { [number]: { string } },
	DropCountByNight = {
		[1] = { 5, 6 }, -- ✻ mỗi ván 5–6 món
		[2] = { 6, 7 }, -- ✻ Đêm 2
	} :: { [number]: { number } },
	TaskBuildingWeight = 2,       -- ✻ điểm nằm trong toà có task của ván được bốc nhiều gấp bấy nhiêu lần
	-- Tác dụng từng món (GDD 2.6). Số có ✻ là đề xuất, chỉnh sau playtest
	NoticeSeconds = 2.5,          -- dòng báo trên ô đồ khi dùng không được ("Pin còn đầy"…)
	NuocTangLuc = { Stamina = 0.6 },                 -- hồi 60% stamina
	BangCoChan = { SpeedMult = 1.2, Seconds = 10 },  -- nhanh hơn 20% trong 10 giây
	ChaiThuyTinh = {
		Speed = 55,               -- ✻ stud/giây lúc ném
		Lift = 12,                -- ✻ cộng thêm hướng lên cho chai bay vòng cung
		Gravity = 60,             -- ✻ stud/giây²
		MaxSeconds = 3,           -- bay quá lâu không chạm gì thì vỡ tại chỗ
		-- bán kính tiếng vỡ: Config.Noise.Bottle
	},
	ChiaVanNang = { Range = 25 }, -- ✻ đứng trong bấy nhiêu stud quanh cửa cần chìa (bước NeedsKey) thì dùng được
	BangGac = { Range = 8, Sanity = 15 },            -- cứu đồng đội đang bò trong tầm, đứng dậy ngay, +15 sanity
	PhaoSang = {
		Seconds = 20,
		Radius = 30,              -- ✻ tầm sáng (PointLight.Range, tối đa 60)
		Brightness = 3,           -- ✻
		Color = Color3.fromRGB(255, 90, 60),
		-- Quăng (Nam 16/12, góp ý #5): bay vòng cung như chai thuỷ tinh, nằm yên rồi mới tính Seconds
		Throw = {
			Speed = 40,           -- ✻ stud/giây lúc quăng (chai: 55)
			Lift = 10,            -- ✻ cộng thêm hướng lên cho bay vòng cung
			Gravity = 60,         -- ✻ stud/giây²
			MaxSeconds = 3,       -- bay quá lâu không chạm gì thì rơi tại chỗ
			FloorNormalY = 0.6,   -- mặt có pháp tuyến hướng lên từ mức này là sàn: nằm luôn; thấp hơn là tường, rơi xuống
			FallDepth = 40,       -- dò sàn bên dưới chỗ đập tường bấy nhiêu stud
			Spin = 10,            -- rad/giây, xoay lộn khi bay
		},
	},
	PhaoChuot = { StunSeconds = 5, Sanity = -10 },
	-- Món ở ô đang chọn hiện ở tay phải (ItemService, Nam 16/12)
	Held = {
		MaxSize = 1.6,                -- ✻ cạnh dài nhất của model cầm tay (stud); to hơn thì thu nhỏ lại
		Offset = CFrame.new(0, 0, 0), -- ✻ dịch / xoay món so với điểm cầm RightGripAttachment
	},   -- bị tóm thì nổ: thoát ra, quái choáng 5 giây, −10 sanity
}

-- Cửa hàng lobby và lương cuối đêm (Tiến 18/12). Bản cơ bản: tính theo số task cả đội làm xong.
-- Ví dụ thắng Đêm 1 với 6 task: 6 × 40 + 100 = 340 lương, đủ mua 2–3 món.
Config.Shop = {
	CounterRange = 14,      -- stud: phải đứng gần quầy QuayMuaDo mới mua/trả được
	PayPerTask = 40,        -- ✻ mỗi task tự mình làm xong được bấy nhiêu (Tiến 30/12; trước: trả theo task của cả đội)
	WinBonus = 100,         -- ✻ thắng đêm cộng thêm; thua chỉ nhận phần task
	-- Thắng boss (Đêm 2) cộng thêm đủ tiền mua 2 món đắt nhất shop (tính từ Config.Items.Price, PayrollService)
	GiveWaitSeconds = 10,   -- đầu đêm chờ dữ liệu người chơi tối đa bấy nhiêu giây rồi mới phát đồ
}

Config.World = {
	SafeCheckSeconds = 0.25		   -- Cứ 0.25s thì check xem player có ở safe zone 1 lần hay không
}

Config.Hiding = {
	LockerMaxSeconds = 60,        -- ở tủ quá 60 giây thì bị đẩy ra
	HoldSeconds = 0,              -- (0,5 → 0, Thành 02/12) bấm E là vào / ra chỗ trốn, không cần giữ
	LockerCloseDelay = 0.15,      -- (0,8 → 0,15, Thành 15/12) vào tủ xong bao lâu thì cửa bắt đầu tự đóng (đã tính là trốn từ lúc vào)
	LockerDoorSeconds = 0.2,      -- (0,35 → 0,2, Thành 15/12) thời gian một lần mở/đóng cửa tủ
	LockerDoorAngle = 100,        -- góc mở cửa tủ (độ)
	-- Canh vạch khi núp tủ (Services/Monsters/HideCheckService + Controllers/Monsters/HideCheck, Thành 15/12):
	-- khuất trong tủ FirstSeconds giây thì hiện lần 1; bấm trúng xanh 1 lần là qua, rồi cứ IntervalSeconds giây hiện
	-- lại, lần sau khó hơn. Bấm trượt hoặc hết RoundSeconds là bị đẩy ra khỏi tủ.
	Check = {
		Enabled = true,
		Kinds = { Locker = true } :: { [string]: boolean }, -- loại chỗ trốn có canh vạch (giường, buồng vệ sinh thì không)
		FirstSeconds = 3,
		IntervalSeconds = 5,     -- qua một lần thì bấy nhiêu giây sau hiện lần kế
		RoundSeconds = 4,        -- mỗi lần có bấy nhiêu giây để bấm
		GraceSeconds = 1,        -- server chờ thêm (trễ mạng) rồi mới tính là hết giờ
		LockSeconds = 10,        -- trượt bị đẩy ra thì tủ đó khoá bấy nhiêu giây, bấm vào hiện "Tủ bị khóa"
		-- Theo lần (lần 4 trở đi giữ như lần 3). Thời gian vạch nằm trong xanh = GreenPct / 100 / Speed giây:
		-- 0,21 → 0,12 → 0,053 giây, bằng Bẻ khoá MG8 lúc đầu (xanh 15% vòng, 260°/giây) → mốc cuối (5%, 340°/giây)
		GreenPct = { 22, 14, 8 } :: { number },
		Speed = { 1.05, 1.2, 1.5 } :: { number }, -- chiều dài thanh / giây
	},
}

Config.Knockdown = {
	-- (Tiến 29/12) Trước: nằm 30 giây với mọi nhóm, sanity trừ đều tổng 30/35 theo đêm, nên cứu nhanh gần như không mất gì
	-- (spam cứu). Giờ mất ngay một cú rồi mới trừ dần; nhóm 3–4 người nằm hết giờ thì tổng là 25/30.
	DownedSeconds = 30,           -- lâu nhất; minimap lấy làm trọn vòng đếm ngược
	DownedSecondsByPlayers = { 15, 20, 30, 30 }, -- ✻ tự đứng dậy sau bấy nhiêu giây, theo số người chưa chết 1–4 (như Boss.SelfReviveSeconds)
	HitLossByNight = { 10, 15 },  -- ✻ sanity mất ngay lúc gục, theo đêm 1/2
	HitLeaves = 5,                -- ✻ cú mất ngay không kéo sanity xuống dưới mức này, để còn kịp cứu
	DrainEverySeconds = 2,        -- ✻ rồi −1 mỗi bấy nhiêu giây
	ReviveHoldSeconds = 3,
	ImmuneSeconds = 3,            -- (5 → 3, Thành 02/12) bất tử bấy nhiêu giây sau khi đứng dậy
}

Config.Monster = {
	-- (Thành 17/12) Quái mạnh dần theo task đã xong của đêm (TasksDone / TasksTotal), mọi loại quái:
	--   hệ số = Min (0,85) khi chưa xong task nào → Max (1,5) khi xong hết. Khoá trong Keys nhân hệ số (to hơn = mạnh hơn),
	--   khoá trong InverseKeys chia hệ số (thời gian phát hiện: nhỏ hơn = mạnh hơn).
	TaskScaling = {
		Min = 0.85, -- (Thành 17/12: 0,8 → 0,7 → 0,85)
		Max = 1.5, -- (Thành 17/12: 1,2 → 1,5)
		-- Khoá có mức đầu đêm riêng (thay Min), vẫn lên tới Max (Thành 17/12: nhìn và nghe chạy không yếu đi đầu đêm)
		MinByKey = { SightRange = 1, SightAngle = 1, HearRadiusRun = 1, NoticeSeconds = 1 } :: { [string]: number },
		-- Khoá có mức cuối riêng (thay Max). Thành 17/12: tốc độ đuổi Guard/Intruder (gốc 18 → 22) xong hết task
		-- chỉ lên bắt đầu đuổi 19, đuổi tối đa 22,5 (người chạy 20)
		MaxByKey = { ChaseStartSpeed = 19 / 18, ChaseSpeed = 22.5 / 22 } :: { [string]: number },
		Keys = { "PatrolSpeed", "ChaseStartSpeed", "ChaseSpeed", "SightRange", "SightAngle", "InstantRange",
			"HearRadius", "HearRadiusRun", "HearRadiusSlow", "TouchRadius", "LoseTrackSeconds" },
		InverseKeys = { "NoticeSeconds", "TouchSeconds", "AlertSeconds" },
	},
	-- (Thành 17/12) Dí lâu nhất bấy nhiêu giây (theo task như trên: Min lúc chưa xong task → Max lúc xong hết);
	-- hết giờ thì bỏ dí, đứng yên ChaseGiveUpPause giây rồi về tuyến, bỏ qua người đó GiveUpIgnoreSeconds
	ChaseMaxSeconds = { Min = 12, Max = 20 },
	ChaseGiveUpPause = 2,
	PatrolSpeed = 16,
	ChaseSpeed = 25,              -- 23 → 25 (Thành 01/12)
	ChaseRampSeconds = 4,         -- tăng tốc ChaseStartSpeed → 25 trong 4 giây
	AlertSeconds = 0.8,           -- vừa phát hiện người chơi: đứng im bấy nhiêu giây (phát âm Alert) rồi mới tăng tốc từ 0 đuổi; 0 = dí ngay
	StartAcceleration = 16, 	  -- đứng yên thì tăng từ 0 -> 16 trong 1s
	LoseTrackSeconds = 8,
	CooldownSeconds = 30,         -- yên 30 giây sau mỗi lần bắt hoặc mất dấu
	BreachSeconds = 2,            -- quái mở cửa đã đóng mất 2 giây
	SearchSeconds = 6,            -- lục gầm giường, buồng vệ sinh
	Night1Sensitivity = 1,        -- GDD v1.0 (quyết định 2): Đêm 1 không nhạy hơn các đêm sau
	DetectionCap = 2,             -- tạm: trần của Detection.Multiplier

	-- Hệ số phát hiện (Roadmap 4.2): tạm cộng dồn, chờ Design chốt câu hỏi 1
	LockedPerMinuteBonus = 0.2,   -- +20% mỗi phút bị khóa ở 5h
	DarkZoneBonus = 0.5,          -- +50% khi người chơi ở khu bị cúp điện tới sáng
	GroupBonus = 0.25,            -- GDD v0.6 4.10: mỗi người thêm vào nhóm, Guard và Intruder phát hiện dễ hơn 25%
	GroupRadius = 10,             -- tạm: đồng đội trong bán kính này tính là "đi cùng"
	LateNightBonus = 0,           -- chờ câu hỏi 1: cộng thêm khi về khuya
	LateNightFromMinute = 240,    -- tạm: từ 4h là "về khuya"

	-- Tìm đường (PathfindingService). Kích thước theo quái tạm Guard thu còn ~6,3 stud để lọt cửa
	AgentRadius = 1, -- model Guard rộng 2 stud; 1.5 thì không lọt lối hẹp (nhà vệ sinh khu 1)
	AgentHeight = 6.5,
	WaypointSpacing = 4,
	LookAheadDistance = 3,        -- nhắm điểm trên đường cách bấy nhiêu stud phía trước (lớn = rẽ mượt hơn nhưng cắt góc nhiều hơn)
	ArriveDistance = 1,           -- cách đích bấy nhiêu stud là tới nơi
	TurnSpeed = 540,              -- độ/giây: tốc độ xoay hướng đi tối đa
	StuckSeconds = 1,             -- không nhích được 0,5 stud trong bấy nhiêu giây là kẹt
	MaxDropHeight = 5,            -- đường có nhảy: không nhảy xuống chỗ thấp hơn bấy nhiêu stud (ban công)
	StuckRetries = 1,             -- kẹt bấy nhiêu lần (mỗi lần tính lại đường) thì dịch chuyển qua chỗ kẹt (1 → kẹt 2 giây là dịch chuyển)
	StuckHopMax = 6,              -- dịch chuyển khi kẹt: tối đa bấy nhiêu stud dọc đường (lấy chỗ trống gần nhất)
	StuckHopMaxRise = 4,          -- dịch chuyển khi kẹt: sàn chỗ đặt cao hơn chân quái tối đa bấy nhiêu stud (cầu thang được, mái nhà thì không)
	ChaseHopMinPlayerDistance = 8, -- đang dí mà dịch chuyển khi kẹt: không đặt quái gần người bị dí hơn bấy nhiêu stud
	ChaseStuckGiveUp = 10,        -- đang dí mà bấy nhiêu giây không nhích 5 stud, không lại gần người được thì bỏ dí, về tuyến
	GiveUpIgnoreSeconds = 15,     -- bỏ dí vì kẹt xong: quái đó bỏ qua người vừa dí bấy nhiêu giây (không dí lại ngay)
	SafeZoneGiveUpDistance = 15,  -- (Thành 14/12) đang dí mà quái tới cách khu an toàn (khối SafeZone 41, 42, 33) bấy nhiêu stud
	                              -- thì bỏ dí, về tuyến, bỏ qua người đó GiveUpIgnoreSeconds; nil thì tắt
	RejoinFailLimit = 3,          -- ngoài lúc dí: bấy nhiêu lần liền không tìm được đường thì dịch chuyển về tuyến
	RejoinStuckSeconds = 10,      -- ngoài lúc dí: có đường mà bấy nhiêu giây không nhích được 4 stud thì dịch chuyển về tuyến
	TeleportMinPlayerDistance = 30, -- dịch chuyển về tuyến: điểm đặt khuất mắt mọi người chơi và cách họ ít nhất bấy nhiêu stud

	-- Khối chắn riêng cho Pathfinding (MonsterAI, Workspace/MonsterPathBlockers): vật trong nhà hoặc dưới mái mà
	-- luật chắn vật mỏng ngoài trời bỏ qua, chạy thử thấy quái kẹt. Path tính từ Workspace/CaTrucCuoi (tên cuối trùng
	-- nhiều anh em thì chắn hết), khối phủ hộp bao vật, nới ExtraBlockerMargin mỗi bên, mỗi chiều ngang ít nhất
	-- ExtraBlockerMin; hoặc hộp tự đặt Center/Size.
	ExtraBlockerMargin = 0.5,
	ExtraBlockerMin = 3,
	ExtraBlockers = {
		{ Path = "Khu1.01_NoiThat.01-L8.TuSat_DBD", Note = "tủ sắt L8 tòa 01 sát cửa bắc, dày 1,4 stud" },
		{ Path = "Khu1.01_NoiThat.01-L7.BanChong_1a", Note = "2 chồng bàn L7 tòa 01, khe giữa 1,6 stud" },
		{ Path = "Khu1.01_NoiThat.01-L7.BanChong_2a" },
		-- (Thành 17/12) Bậc đá lên hiên hội trường 12: chắn hai bên mỗi bậc, dài hết bậc tới mép hiên, để quái không
		-- kẹt ở góc giữa thành bậc và tường hiên (bậc 5 bước phía tây, 3 bậc 3 bước phía nam và phía đông)
		{ Name = "BacDa_0712_Nam", Center = Vector3.new(-226, 5.5, -202.15), Size = Vector3.new(10, 7, 3.5),
			Note = "hai bên bậc đá lên hành lang có mái 07–12: quái cắt góc vào mép sàn hành lang" },
		{ Name = "BacDa_0712_Bac", Center = Vector3.new(-226, 5.5, -190.65), Size = Vector3.new(10, 7, 3.5) },
		{ Name = "BacDa_12NamTay_T", Center = Vector3.new(-190.75, 6.5, -232.05), Size = Vector3.new(3.5, 7, 5) },
		{ Name = "BacDa_12NamTay_D", Center = Vector3.new(-181.25, 6.5, -232.05), Size = Vector3.new(3.5, 7, 5) },
		{ Name = "BacDa_12NamDong_T", Center = Vector3.new(3.25, 6.5, -232.05), Size = Vector3.new(3.5, 7, 5) },
		{ Name = "BacDa_12NamDong_D", Center = Vector3.new(12.75, 6.5, -232.05), Size = Vector3.new(3.5, 7, 5) },
		{ Name = "BacDa_12Dong_N", Center = Vector3.new(45.75, 6.5, -202.15), Size = Vector3.new(5.5, 7, 3.5) },
		{ Name = "BacDa_12Dong_B", Center = Vector3.new(45.75, 6.5, -190.65), Size = Vector3.new(5.5, 7, 3.5) },
		{ Path = "Khu1.LoaPhatThanh.CotLoa.CotLoa_Khoi",
			Note = "3 cột loa phát thanh khu 1 (dày 0,6 stud, ngoài trời): Intruder kẹt ở cột gần tòa 01 (-470, -150)" },
		{ Path = "Khu3.26_SanTapTrung.CotLoa_26.CotLoa_Khoi", Note = "cột loa sân tập trung 26" },
		{ Path = "Khu2.12_HoiTruong.Cot.ThanCot",
			Note = "8 cột hành lang hội trường 12 (rộng 1,7 stud): Guard Khu2 đi sát hàng cột, cạ cột kẹt rồi dịch chuyển qua từng cột" },
		-- (Thành 16/12) Kho 27: Pathfinding vẽ đường sát kệ pallet / thùng đạn (cách mặt kệ < 0,9 stud) nên quái cạ kệ,
		-- kẹt rồi dịch chuyển (Intruder kẹt ở (592, 107), (650, 112), (600, 103)). Chạy thử chắn các vật này: hết cạ kệ,
		-- mọi lối trong kho vẫn đi được, tuyến Intruder_Toa27 không đổi.
		{ Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Tay_1" }, { Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Tay_2" },
		{ Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Tay_3" }, { Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Tay_4" },
		{ Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Giua1_1" }, { Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Giua1_2" },
		{ Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Giua1_3" }, { Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Giua1_4" },
		{ Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Giua2_1" }, { Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Giua2_2" },
		{ Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Giua2_3" }, { Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_Giua2_4" },
		{ Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_MeCung_1" }, { Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_MeCung_2" },
		{ Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_MeCung_3" }, { Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_MeCung_4" },
		{ Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_MeCung_5" }, { Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_MeCung_6" },
		{ Path = "Khu3.27_NhaKho.NhaA_KePallet.KePallet_MeCung_7" },
		{ Path = "Khu3.27_NhaKho.NhaA_KePallet.PalletGo" }, { Path = "Khu3.27_NhaKho.ChanLoi.ThungChan_2" },
		{ Path = "Khu3.27_NhaKho.ChanLoi.ThungChan_4" }, { Path = "Khu3.27_NhaKho.ChanLoi.ThungChan_5" },
		{ Path = "Khu3.27_NhaKho.ChanLoi.ThungChan_6" }, { Path = "Khu3.27_NhaKho.ChanLoi.ThungChan_7" },
		{ Path = "Khu3.27_NhaKho.NhaB_KhoDan.ThungDan" }, { Path = "Khu3.27_NhaKho.NhaB_KhoDan.ThungDan_KiemKe_1" },
		{ Path = "Khu3.27_NhaKho.NhaB_KhoDan.ThungDan_KiemKe_2" }, { Path = "Khu3.27_NhaKho.NhaB_KhoDan.ThungDan_KiemKe_3" },
		{ Path = "Khu3.27_NhaKho.NhaB_KhoDan.ThungDan_KiemKe_4" }, { Path = "Khu3.27_NhaKho.NhaB_KhoDan.ThungDan_KiemKe_5" },
		{ Path = "Khu3.27_NhaKho.NhaB_KhoDan.ThungDan_KiemKe_6" }, { Path = "Khu3.27_NhaKho.NhaB_KhoDan.ThungGo" },
		{ Path = "Khu3.27_NhaKho.NhaB_KhoDan.ThungGoLon" }, { Path = "Khu3.27_NhaKho.NhaB_KhoDan.ThungPhuy" },
		{ Path = "Khu3.27_NhaKho.NhaB_KhoDan.KeSat" }, { Path = "Khu3.27_NhaKho.NhaB_KhoDan.KeSat_TD9" },
		{ Path = "Khu3.27_NhaKho.NhaB_KhoDan.BanSuaChua" }, { Path = "Khu3.27_NhaKho.NhaB_KhoDan.KeSungGo_1" },
		{ Path = "Khu3.27_NhaKho.NhaB_KhoDan.KeSungGo_2" },
		-- (Thành 17/12) cửa sổ chớp tầng 1 hội trường 12 mở chéo ra hiên (Khung_Gop xoay −45°, va chạm Precise):
		-- Intruder tuyến Intruder_Toa12 trèo lên khung ở (−203, −157) rồi kẹt lặp lại. Chắn sát tường (z −158 → −155),
		-- cao từ sàn hiên 9,5 tới đỉnh khung; không chắn hết phần nhô (tới −154) để Guard tuyến Khu2_Dem1_Moi vẫn đi
		-- dọc hiên (chắn hết thì Guard phải xuống đất vòng ra ngoài).
		{ Name = "CuaSoChop12_-199", Center = Vector3.new(-199.15, 15.05, -156.50), Size = Vector3.new(12.9, 11.1, 3.0) },
		{ Name = "CuaSoChop12_-188", Center = Vector3.new(-188.40, 13.95, -157.25), Size = Vector3.new(6.6, 8.9, 1.5) },
		{ Name = "CuaSoChop12_-165", Center = Vector3.new(-164.65, 14.85, -156.50), Size = Vector3.new(12.9, 10.7, 3.0) },
		{ Name = "CuaSoChop12_-147", Center = Vector3.new(-147.15, 12.60, -156.50), Size = Vector3.new(7.1, 6.2, 3.0) },
		{ Name = "CuaSoChop12_-39", Center = Vector3.new(-39.25, 14.45, -156.50), Size = Vector3.new(12.9, 9.9, 3.0) },
		{ Name = "CuaSoChop12_-22", Center = Vector3.new(-21.75, 16.50, -156.50), Size = Vector3.new(12.9, 14.0, 3.0) },
		{ Name = "CuaSoChop12_-13", Center = Vector3.new(-13.25, 15.05, -156.50), Size = Vector3.new(12.9, 11.1, 3.0) },
		{ Name = "CuaSoChop12_4", Center = Vector3.new(4.15, 13.95, -156.50), Size = Vector3.new(7.1, 8.9, 3.0) },
		{ Name = "CuaSoChop12_17", Center = Vector3.new(17.25, 15.90, -156.50), Size = Vector3.new(12.9, 12.8, 3.0) },
	},

	-- Mắt và tai (tạm, GDD chưa ghi số)
	SightRange = 60,              -- stud, nhân với Detection.Multiplier
	HearHeight = 10,              -- vòng nghe là elip dẹt: nửa chiều cao bấy nhiêu stud (tầng cách nhau ~8; > 8 thì nghe được tầng kề ở gần)
	HearThroughWalls = false,     -- (Thành 02/12) vòng nghe bước chân 360°: có tường chắn thì không nghe; true = nghe xuyên tường (tiếng ồn task, cửa vẫn luôn xuyên tường)
	SightAngle = 110,             -- độ, cả nón nhìn
	SenseSeconds = 0.2,           -- nhịp kiểm tra nhìn
	SeeThroughTransparency = 0.5, -- mắt quái nhìn xuyên part có Transparency từ mức này (kính CuaSo = 0.55)

	CatchRange = 3.5,          -- stud: cách người chơi bấy nhiêu thì tính là bắt
	CatchScareSeconds = 2.5,   -- GDD v1.0 5.1: bị bắt thì camera khoá nhìn quái 2,5 giây rồi mới phát Caught
	CatchLimit = 2,            -- ✻ GDD v1.0 5.4: mỗi người bị bắt tối đa bấy nhiêu lần mỗi CatchWindowSeconds…
	CatchWindowSeconds = 300,  -- ✻ …(5 phút)…
	CatchIgnoreSeconds = 30,   -- ✻ …quá thì mọi quái bỏ qua người đó bấy nhiêu giây, tính từ lúc đứng dậy (28/12)
	-- Đèn nhẹ đi theo quái để thấy chi tiết thân quái trong bóng tối. Đèn đặt NGOÀI thân (trước và sau),
	-- vì đèn nằm trong thân chỉ sáng xung quanh, mặt ngoài thân vẫn tối. Brightness = 0 thì không gắn
	GlowBrightness = 1,                           -- mặc định (Shade dùng số này); Guard và Intruder có số riêng
	GlowRange = 7,                                -- stud: đủ phủ thân quái, ít tràn ra xung quanh
	GlowColor = Color3.fromRGB(255, 150, 100),    -- đỏ cam nhạt như đèn dầu cũ
	GlowOffsets = {                               -- vị trí đèn so với tâm quái (Z âm là phía trước mặt)
		Vector3.new(0, 1.5, -3),                  -- trước mặt, ngang ngực
		Vector3.new(0, 1.5, 3),                   -- sau lưng
	} :: { Vector3 },
	ChaseRepathSeconds = 0.4,  -- lúc dí, tính lại đường tối đa mỗi bấy nhiêu giây
	RepathMinMove = 2,         -- người chơi dịch ít hơn bấy nhiêu stud thì không tính lại đường
}

-- Guard (GuardAI, D2). Các khóa trùng tên Config.Monster (PatrolSpeed, SightRange…) đè lên Config.Monster
-- cho riêng Guard (MonsterAI đọc qua tuning). Bảng { đêm 1, đêm 2, đêm 3 } thì lấy theo đêm.
-- Số theo GDD v1.0 mục 5.1, 5.4, 6.1, 6.2; dấu ✻ là số đề xuất, chỉnh sau playtest.
Config.Guard = {
	GlowBrightness = 2.5,       -- đè Config.Monster.GlowBrightness (28/12)
	PatrolSpeed = 12,           -- tuần tra 12 stud/giây, bằng người đi bộ (GDD 8; Thành 01/12)
	AgentRadius = 1,            -- dí: bán kính 1 để còn lọt cửa (GDD v1.0 6.2)
	PatrolAgentRadius = 2,      -- đi tuần: bán kính 2 để không cọ tường, kẹt góc
	AgentHeight = 7,            -- Guard đã phóng to 20% (cao ~6,6)
	ChaseStartSpeed = 18,       -- dí: tăng nhanh lên 18 rồi 18 → 22 trong ChaseRampSeconds (4 giây) (GDD 16 → 23; Thành 01/12)
	ChaseSpeed = 22,            -- (25 → 22, Thành 02/12) tốc độ dí tối đa riêng Guard (Config.Monster.ChaseSpeed 25 vẫn cho Intruder)
	SightRange = 70,            -- nón nhìn xa 70 stud (GDD 50; 80 → 70 Thành 02/12)
	SightAngle = 65,            -- độ, cả nón nhìn (GDD 100; 75 → 65 Thành 02/12)
	InstantRange = 20,          -- trong nón mà gần hơn bấy nhiêu stud thì dí ngay
	NoticeSeconds = 1,          -- xa hơn InstantRange: phải thấy liên tục bấy nhiêu giây mới dí (GDD 1,5; Thành 01/12)
	LitNoticeFactor = 0.5,      -- người đứng trong vùng sáng: ×0,5
	SlowNoticeFactor = 2,       -- người đang đi chậm (C): ×2
	SoloNoticeMultiplier = 1.2, -- chơi một mình: ×1,2
	HearRadiusRun = 50,         -- ✻ (Thành 01/12) vòng nghe 360°: người đang chạy trong bấy nhiêu stud thì quay về phía họ
	-- (Thành 15/12) Guard tới gần khu an toàn mà có người ở trong: đứng yên nhìn người đó rồi mới đi tiếp.
	-- Đi tuần: cách khu an toàn ≤ SafeZoneStareRange stud thì đứng nhìn; đang dí: tới SafeZoneGiveUpDistance thì đứng nhìn
	-- rồi bỏ dí. Intruder không có các khóa này nên vẫn bỏ dí ngay như cũ.
	SafeZoneStareSeconds = 3,
	SafeZoneStareRange = 20,
	SafeZoneStareCooldown = 30, -- đứng nhìn xong bấy nhiêu giây mới đứng nhìn lần nữa (đi tuần)
	HearRadius = 30,            -- ✻ (10 → 30, Thành 01/12) vòng nghe 360°: người đi bộ
	HearRadiusSlow = 10,        -- ✻ (5 → 10) người đi chậm: vòng nghe nhỏ lại
	TouchRadius = 4,            -- ✻ vòng chạm 360°: ở trong vòng…
	TouchSeconds = 0.5,         -- ✻ …quá bấy nhiêu giây (kể cả đứng yên sau lưng) thì bị bắt luôn
	DetectionCap = 2,           -- trần Detection.Multiplier cho Guard
	SearchSeconds = 6,          -- mất dấu: tới chỗ thấy cuối lục 6 giây; cũng là thời gian lục gầm giường
	LoseTrackSeconds = 8,       -- khuất tầm nhìn bấy nhiêu giây thì mất dấu
	LoseQuietSeconds = 15,      -- mất dấu xong yên 15 giây rồi tuần tiếp
	CatchQuietSeconds = 15,     -- bắt xong: lùi đi, yên 15 giây
	-- (28/12) Bắt xong thì tuần tra tránh chỗ đó suốt lúc người kia nằm bò và thêm CatchAwaySeconds sau khi đứng dậy;
	-- trong lúc ấy riêng con này không để ý người đó (đồng đội thì vẫn thấy)
	CatchAwayRange = 120,       -- ✻ stud
	CatchAwaySeconds = 20,      -- ✻
	SafeZoneWaitSeconds = 5,    -- ✻ đang dí mà người chơi chạy vào khu an toàn: đứng ngoài bấy nhiêu giây rồi bỏ đi
	StartGraceSeconds = 30,     -- ✻ (45 → 30, Thành 17/12) 30 giây đầu đêm chỉ đi tuần, chưa phát hiện (thời gian đọc bảng)
	SpawnMinPlayerDistance = 120, -- xuất hiện cách mọi người chơi ít nhất bấy nhiêu stud…
	SpawnMinSafeDistance = 60,    -- …và cách khu an toàn ít nhất bấy nhiêu stud
	ReverseChance = 0.3,        -- tới cuối tuyến 30% đảo chiều
	StayOutdoors = true,        -- chỉ vào nhà khi đang dí: nghe ồn / mất dấu trong tòa thì tới chỗ ngoài trời sát tường gần nhất (Thành 02/12)
	IndoorChance = { 0, 0.5 },  -- ✻ theo đêm 1/2 (Tiến 30/12): phần lần nghe ồn / mất dấu trong tòa mà Guard vào tận nơi xem
	LureIgnoreCount = 2,        -- chống dụ (Thành 02/12): nghe ồn trong cùng một tòa lần thứ bấy nhiêu thì bỏ qua tòa đó (ồn task không tính)…
	LureWindowSeconds = 60,     -- …mỗi lần cách lần trước không quá bấy nhiêu giây…
	LureIgnoreSeconds = 60,     -- …bỏ qua tiếng ồn của tòa đó bấy nhiêu giây, còn ồn thì gia hạn

	LightSensitiveCount = 1,  -- mỗi đêm bấy nhiêu Guard nhạy sáng (D2.3)
	LightSeconds = 1.5,       -- bị đèn pin chiếu thẳng mặt liên tục bấy nhiêu giây thì lao tới
	LightAngle = 20,          -- tạm, chờ Design (câu hỏi 3): mặt Guard lệch khỏi tâm chùm đèn tối đa bấy nhiêu độ
	LightRange = 40,          -- tạm, chờ Design (câu hỏi 3): xa hơn bấy nhiêu stud thì đèn không tính
	LightCheckSeconds = 0.1,  -- nhịp kiểm tra
}

-- Intruder (IntruderAI). Số theo GDD v1.0 mục 5.2, 6.1, 6.3; ✻ là số đề xuất, chỉnh sau playtest.
-- Các khóa trùng tên Config.Monster (SightRange, HearRadius…) đè lên Config.Monster cho riêng Intruder.
Config.Intruder = {
	GlowBrightness = 1.5,      -- đè Config.Monster.GlowBrightness (28/12)
	CountByNight = { [1] = 1, [2] = 2 } :: { [number]: number }, -- Đêm 2: khu 2 và khu 3 mỗi khu 1 con (OnePerZone)
	OnePerZone = true, -- (Thành 15/12) mỗi khu tối đa 1 Intruder: con mới vào khu chưa có con nào, đổi tòa chỉ trong khu mình
	-- Tòa Intruder vào được theo đêm (BuildingId). Đêm không ghi thì mọi tòa có IntruderPoint
	BuildingsByNight = { [1] = { "12", "01", "07", "16", "02", "10", "37" } } :: { [number]: { string } }, -- (GDD ch.6 P0, Thành 15/12: thêm toà có task Đêm 1; toà chưa có tuyến / IntruderPoint thì code tự bỏ qua)
	RoamSeconds = { [1] = 35, [2] = 60 } :: { [number]: number }, -- ở mỗi tòa bấy nhiêu giây (Đêm 1: 45 → 35, GDD ch.6 P0)
	FirstSpawnSeconds = 45,    -- ✻ xuất hiện sau bấy nhiêu giây kể từ lúc vào ca (90 → 45, GDD ch.6 P0)
	SpawnRetrySeconds = 15,    -- không có tòa / điểm nào thoả thì chờ bấy nhiêu giây rồi thử lại
	SpawnMinPlayerDistance = 60, -- điểm xuất hiện cách mọi người chơi ít nhất bấy nhiêu stud (và không ai nhìn thấy)…
	SpawnMinSafeDistance = 60,   -- …và cách khu an toàn ít nhất bấy nhiêu stud
	RevisitSeconds = 150,      -- ✻ tòa vừa ở (hoặc vừa bắt người) trong bấy nhiêu giây xuống cuối danh sách chọn
	QuietFillSeconds = 20,     -- ✻ người làm task trong tòa mà yên bấy nhiêu giây (không bị dí, không gần quái) là "lặng" (30 → 20, GDD ch.6 P0)
	QuietFillCooldown = 60,    -- ✻ hai lần bù khoảng lặng cách nhau ít nhất bấy nhiêu giây (90 → 60, GDD ch.6 P0)
	QuietNearMonster = 20,     -- stud: quái ở gần hơn bấy nhiêu thì người đó không còn "lặng"
	InRoomBias = 0.6,          -- trong tòa: 60% đi về phía phòng có người, 40% lảng vảng giữa các IntruderPoint
	ChaseLeash = 10,           -- không dí ra ngoài tòa quá bấy nhiêu stud (trừ Alarm/Siren)
	StayIndoors = true,        -- đang ở trong tòa mà nghe ồn ngoài tòa thì chỉ nghi ngờ (quay nhìn tại chỗ), không ra ngoài (Thành 02/12)
	SightRange = 40,           -- ✻ (25 → 40, Thành 01/12) thấy người trong bấy nhiêu stud (trong tòa) thì dí
	HearRadiusRun = 25,        -- người chạy (Thành 01/12)
	HearRadius = 18,           -- người đi bộ; cảm nhận gần 360° như Guard (10 → 18, Thành 01/12)
	HearRadiusSlow = 10,       -- 5 → 10
	TouchRadius = 4,
	TouchSeconds = 0.5,
	ChaseStartSpeed = 18,      -- dí 18 → 22 stud/giây (16 → 23 trước 01/12)
	ChaseSpeed = 22,           -- (25 → 22, Thành 02/12) tốc độ dí tối đa riêng Intruder
	SearchSeconds = 6,
	LoseQuietSeconds = 15,
	CatchQuietSeconds = 15,
	AgentRadius = 1.25,        -- model 2,6 × 4,2 × 3,3: lọt cửa, hành lang (1 thì thân cọ góc bàn ghế)
	AgentHeight = 5,
	PatrolAgentRadius = 2,     -- đi lảng vảng, đi giữa các tòa: tránh cọ tường (không ra đường thì dùng AgentRadius)
	PauseSeconds = { 2, 4 } :: { number },  -- ✻ dừng ở mỗi IntruderPoint (ngẫu nhiên trong khoảng)
	-- ✻ xác suất vào/ra tòa bằng cửa sổ IntruderPha (tòa có cửa sổ); Đêm 3 ưu tiên cửa sổ
	WindowChance = { [1] = 0.25, [2] = 0.25 } :: { [number]: number },
	WindowBreakSeconds = 3,    -- phá cửa sổ
	WindowStandOff = 3,        -- stud: chỗ đứng phá / chỗ đáp cách mặt kính
	WindowSoundRange = 60,     -- stud: tiếng kính vỡ
	GlassSoundId = "",         -- chưa có âm thanh kính vỡ
	VaultSeconds = 2,          -- dự phòng khi chưa nạp được clip Jump
	KnockSeconds = 1.6,        -- dự phòng khi chưa nạp được clip KnockDoor
	KnockLoops = 1,            -- clip KnockDoor đã đủ 3 tiếng gõ thì 1; clip chỉ 1 tiếng thì 3
	KnockMemory = 20,          -- ✻ giây: đã gõ cửa này thì không gõ lại trong bấy nhiêu giây
	KnockSoundId = "",         -- chưa có âm thanh gõ cửa
	KnockSoundRange = 40,      -- ✻ stud
	NoiseMemory = 30,          -- ✻ giây: tiếng ồn task còn tính là "vừa có" khi chọn tòa
	BuildingMargin = 6,        -- stud: nới hộp tòa khi tự tính từ IntruderPoint (tòa chưa có khối Building)
	ArriveDistance = 3,        -- stud: cách đích bấy nhiêu là tới
	MaxRetries = 4,            -- đi không tới bấy nhiêu lần thì đổi cách (cửa sổ → cửa, tòa khác)
	TransferExitStep = 8,      -- (Thành 02/12) đổi tòa: ra khỏi hộp tòa bấy nhiêu stud (phía gần nhất) rồi biến mất, hiện ở tòa đích
	TransferMaxSeconds = 10,   -- (25 → 10, Thành 02/12) đi ra mãi không được quá bấy nhiêu giây thì biến mất tại chỗ (khuất mắt người chơi)
	TransferForceSeconds = 10, -- (20 → 10, Thành 02/12) đổi tòa quá bấy nhiêu giây (tính từ lúc bắt đầu rời tòa) thì biến mất bất chấp có người nhìn
	TransferAwayStep = 20,     -- có người nhìn: đi tiếp bấy nhiêu stud ra xa người gần nhất thay vì đứng chờ
	RedOutlineRange = 80,      -- stud: client vẽ viền đỏ quanh tòa có Intruder trong tầm này
}

-- Bé gái khóc trong góc phòng (Sinh 22/12; Monsters/CryingGirlService + client Monsters/CryingGirlFx).
-- Mỗi lúc cả server có một bé, mỗi người chỉ bị vồ một lần mỗi đêm. Bấm E thì bé nín; người bấm quay đi là bé hiện trước mặt và vồ, chỉ người đó thấy.
Config.CryingGirl = {
	Enabled = true,
	SanityLoss = 5,             -- như Config.Scare.SanityLoss
	StartGraceSeconds = 60,     -- vào đêm bấy nhiêu giây mới có bé
	RespawnSeconds = 120,       -- hù xong (hoặc bé biến mất) bấy nhiêu giây mới có bé ở phòng khác
	RetrySeconds = 5,           -- không tìm được góc phù hợp thì bấy nhiêu giây sau thử lại
	StaySeconds = 150,          -- không ai lại gần (NearRange) trong bấy nhiêu giây thì đổi phòng
	NearRange = 40,             -- stud
	MinPlayerRange = 35,        -- stud: bé chỉ hiện cách mọi người chơi ít nhất bấy nhiêu và ngoài tầm nhìn
	MaxPlayerRange = 160,       -- … và trong tầm này của ít nhất một người, để có cơ hội gặp
	UnlockChance = 0.5,         -- tỉ lệ bé chuyển vào phòng vừa được mở khoá
	UnlockRange = 45,           -- stud: điểm trong phòng cách cửa vừa mở khoá tối đa bấy nhiêu
	UnlockMinPlayerRange = 10,  -- stud: phòng vừa mở khoá thì được hiện gần người chơi hơn

	-- Tìm góc phòng quanh điểm IntruderPoint (Kieu = Phong)
	CornerReach = 30,           -- stud: tường xa nhất tính từ điểm trong phòng
	CornerGap = 1.35,           -- stud: từ tâm bé tới mỗi mặt tường
	CornerOpen = 5,             -- stud: phía trước bé phải trống ít nhất bấy nhiêu

	InteractRange = 8,          -- stud: tới gần bấy nhiêu thì bấm E được
	TurnDegrees = 70,           -- quay khỏi bé quá bấy nhiêu độ là bị vồ ngay
	QuietMaxSeconds = 120,      -- nín rồi mà người bấm không quay đi: bấy nhiêu giây thì bé biến mất

	-- Phía client
	Line = "Hey... are you okay?",
	LineSeconds = 3.5,
	LineFadeSeconds = 0.4,
	QuietBlendSeconds = 0.7,    -- từ gục khóc sang ngẩng lên
	LungeSeconds = 0.16,        -- lao từ LungeFrom tới LungeTo stud trước camera (không có nhịp chuẩn bị)
	LungeFrom = 6,
	LungeTo = 1.35,
	HoldSeconds = 1,            -- bám trước mặt bấy nhiêu giây rồi tắt phụt
	ShakeDegrees = 2.5,
	BlackSeconds = 0.12,        -- màn hình đen bấy nhiêu giây lúc tan, rồi sáng dần trong BlackFadeSeconds
	BlackFadeSeconds = 0.6,
	DrawRange = 120,            -- stud: xa hơn thì không cử động model cho nhẹ máy
}

-- Quả bóng rổ tự nảy, cầm và ném được (Sinh 25/12; World/BasketballService + client Player/Basketball)
Config.Basketball = {
	Nights = { [2] = true } :: { [number]: boolean }, -- đêm bóng tự nảy; cầm và ném thì đêm nào cũng được
	HauntRange = 45,            -- stud: đi ngang trong tầm này thì bóng đang nằm im tự nảy
	HauntMinRange = 8,          -- stud: đứng sát bóng rồi thì không tự nảy
	CooldownSeconds = 60,       -- hai lần tự nảy cách nhau ít nhất bấy nhiêu giây
	ResetRange = 75,            -- stud: mọi người đi xa bóng và xa sân hơn mức này thì bóng về chỗ cũ, chờ lượt sau
	Tosses = 4,                 -- số lượt chuyền qua lại mỗi lần tự nảy
	TossSeconds = 1.6,          -- sau bấy nhiêu giây, lần chạm đất kế tiếp thì bóng bị chuyền ngược lại
	TossDistance = 16,          -- stud: hai đầu đường chuyền
	TossHeight = 6,             -- stud: độ cao cú chuyền
	FirstHop = 0.5,             -- cú chạm đất đầu tiên ở phần này của quãng đường, phần còn lại bóng nảy tiếp tới

	PickupRange = 8,            -- stud
	HoldOffset = CFrame.new(0, -0.35, -0.35), -- bóng so với điểm cầm RightGripAttachment
	ReleaseDistance = 2.5,      -- stud: bóng rời tay ở trước mặt
	ThrowSpeed = 60,            -- stud/giây
	ThrowLift = 22,             -- cộng thêm hướng lên cho bay vòng cung
	Spin = 12,                  -- rad/giây

	Density = 0.3,
	Friction = 0.6,
	Elasticity = 0.8,           -- độ nảy
	RollDrag = 0.35,            -- mỗi giây mất khoảng bấy nhiêu phần tốc độ ngang
	FallDepth = 10,             -- stud: rơi thấp hơn chỗ cũ bấy nhiêu thì đưa về

	MinImpact = 12,             -- stud/giây: va nhẹ hơn thì không kêu
	LoudImpact = 80,            -- va từ mức này là to nhất
	BounceGapSeconds = 0.07,
	HearRange = 90,             -- stud, bằng MaxDistance của Mot_BongNay

	-- Nhử: ném lần thứ LureThrows trong đêm thì bóng bị kéo ra xa, đuổi theo hoặc quay lưng thì bị ma hù (mỗi đêm 1 lần)
	LureThrows = 3,
	LureLandSeconds = 4,        -- quá bấy nhiêu giây chưa chạm đất thì cũng bắt đầu kéo
	LureDelaySeconds = 1,       -- chạm đất rồi khựng lại bấy nhiêu giây trước khi bị kéo
	LureGrip = 5,               -- càng lớn thì khựng lại và đổi hướng càng gấp
	LurePullSeconds = 1.5,      -- tự trôi ra trước, trong lúc này chưa hù
	LurePullSpeed = 10,         -- stud/giây
	LureKeepRange = 18,         -- stud: người chơi lại gần hơn mức này thì bóng chạy tiếp
	LureSpeedPerStud = 3,       -- gần thêm 1 stud thì bóng nhanh thêm bấy nhiêu stud/giây
	LureMaxSpeed = 30,
	LureLookAhead = 14,         -- stud: nhìn trước để né tường, hàng rào
	LureChase = 24,             -- stud: đuổi theo được bấy nhiêu thì ma nhảy ra
	LureCatchRange = 4,         -- stud: dồn được bóng vào góc thì cũng bị hù
	LureTurnDegrees = 100,      -- quay mặt lệch khỏi bóng quá bấy nhiêu độ là bị hù
	LureGhostDistance = 9,      -- stud: ma bắt đầu lao tới từ đây, trước mặt người chơi
	LureMaxSeconds = 60,        -- đứng nhìn mãi thì bóng thôi nhử, lần ném sau lại bị
}

-- Cái chuông trên quầy kho quân trang, ai cũng bấm được (Sinh 25/12; World/BellService + client Player/Bell)
Config.Bell = {
	Nights = { [2] = true } :: { [number]: boolean },
	Range = 8,                  -- stud
	GapSeconds = 0.35,          -- hai tiếng chuông cách nhau ít nhất bấy nhiêu giây

	-- Bấm đủ Rings lần thì chính người đó bị hù bằng hình 2D (client Monsters/BellScareFx), mỗi người mỗi đêm một lần.
	-- Các mốc At tính bằng giây từ lúc màn hình đen
	Scare = {
		Rings = 5,
		Images = {              -- 768 × 1024, nền trong suốt
			Opening = "",
			Scream = "",
			Hand = "",
		},
		SoundAt = 0.12,         -- tiếng STOP (chữ "o" bật ra khoảng 0,13 giây sau)
		FaceAt = 0.15,          -- mặt ma lao vào
		LungeSeconds = 0.11,
		Shake = 0.045,          -- phần chiều cao màn hình
		HandAt = 0.75,          -- bàn tay đập vào màn hình
		BlackAt = 1.6,          -- tắt hết hình, còn màn đen
		EndAt = 1.7,            -- bắt đầu mờ về game
		FadeSeconds = 0.5,
	},
}

-- Chữ "LIGHTS OFF" trên bảng (Sinh 25/12; Monsters/BoardScareService + client Monsters/BoardScrawlFx).
-- (Tiến 25/12: "DIE !!!" → "LIGHTS OFF", các bóng ma chỉ ghét ánh đèn. Chữ dài hơn nên viết nhanh hơn, vẫn hơn 6 giây)
-- Xoá xong bảng của task Tidy the classroom thì đèn phòng nhấp nháy liên tục và chữ nguệch ngoạc tự hiện trên bảng.
Config.BoardScare = {
	Enabled = true,
	Nights = { [1] = true } :: { [number]: boolean },
	SwitchStep = 3,             -- bước tắt đèn trong TaskDefs DonLop: tắt đèn phòng xong thì đèn thôi nhấp nháy
	NoSwitchSeconds = 30,       -- phòng không có công tắc (hoặc đã tắt đèn trước): nhấp nháy bấy nhiêu giây
	-- Đèn tính là của phòng khi ở trước mặt bảng, trong khung này (stud, tính từ tâm bảng)
	RoomDepth = 30,
	RoomHalfWidth = 10,
	RoomHeight = 12,

	Text = "LIGHTS OFF",        -- chữ mới thì thêm nét vào GLYPHS của BoardScrawlFx
	Color = Color3.fromRGB(190, 14, 14),
	WriteDelaySeconds = 1.2,    -- đèn nhấp nháy bấy nhiêu giây rồi chữ mới bắt đầu hiện
	-- Viết từng nét: mỗi nét tô qua tô lại Passes lượt, kèm một tiếng phấn rít (Bang_PhanRit, Bang_PhanViet)
	StrokeSpeed = 14,           -- tốc độ kéo phấn, chiều cao chữ mỗi giây (nhỏ hơn thì viết chậm hơn)
	StrokeMinSeconds = 0.15,    -- nét ngắn (dấu chấm) cũng kéo ít nhất bấy nhiêu giây
	StrokePause = 0.08,         -- nhấc phấn giữa hai nét
	LetterPause = 0.06,         -- nghỉ thêm giữa hai chữ
	ScreechStart = 0.45,        -- giây: tua qua đầu file tiếng rít (nhỏ dần lên) để nét nào cũng rít ngay
	ScreechVoices = 4,          -- số tiếng rít khác nhau, thay phiên theo nét
	SoundFade = 0.08,           -- hết nét thì tiếng tắt trong bấy nhiêu giây
	FillWidth = 0.9,            -- phần bề ngang, bề cao mặt bảng dành cho chữ
	FillHeight = 0.8,
	SurfaceGap = 0.04,          -- stud: chữ cách mặt bảng
	Thickness = 0.032,          -- bề dày nét, theo chiều cao chữ
	Jitter = 0.022,             -- độ run của nét, theo chiều cao chữ
	PassDrift = 0.045,          -- mỗi lượt tô lệch nhau tối đa bấy nhiêu, theo chiều cao chữ
	Passes = 3,                 -- số lượt tô mỗi nét
	LetterTilt = 9,             -- độ: mỗi chữ nghiêng ngẫu nhiên tối đa bấy nhiêu
	LightInfluence = 0.45,      -- 1: đèn tắt thì chữ tối hẳn; 0: luôn rõ
}

-- Cảnh hù ngẫu nhiên (Thành 02/12, bản thử; Monsters/ScareService + client Monsters/ScareFx).
-- Chỉ người bị hù thấy quái (dựng ở client), trừ SanityLoss. Model: ReplicatedStorage/ScareModels/<Model>.
-- Cảnh kinh dị gắn với task Đêm 1 (26/12; Monsters/TaskScareService + client Monsters/TaskScareFx).
-- Chỉ người đang làm task thấy và nghe, không trừ sanity.
Config.TaskScare = {
	Enabled = true,
	Nights = { [1] = true } :: { [number]: boolean },
	Chance = 0.6,               -- mỗi cảnh gieo một lần cho mỗi người mỗi đêm
	MaxPerNight = 3,            -- mỗi người tối đa bấy nhiêu cảnh một đêm
	HoldSeconds = {             -- giữ chỗ để cảnh hù khác không chen vào
		Shelf = 25, Knock = 16, Taps = 8, Bike = 5, Flood = 16, Speakers = 1, Stage = 4,
		Behind = 14, Relight = 10,
	} :: { [string]: number },

	-- (28/12) Behind, Relight: cả hai đêm, gieo mỗi lần xong node tới khi gặp một lần; không tính vào MaxPerNight mà theo
	-- giới hạn "chỉ thấy ma" của Config.Sighting
	Chances = { Behind = 0.4, Relight = 0.4 } :: { [string]: number },
	-- Xong bước thì ma đứng sau lưng, quay ra là thấy rồi tan; không quay lại thì mất không ai biết
	Behind = {
		CloseWaitSeconds = 2,   -- chờ đóng mini game
		DelaySeconds = 0.4,
		Distances = { 10, 8, 6 }, -- stud, thử lần lượt tới khi có chỗ trống
		Angles = { 0, 20, -20, 40, -40 },
		WaitSeconds = 10,       -- chờ người chơi quay lại
		LookDot = 0.8,
		ShowSeconds = 0.7,
		FadeSeconds = 0.15,
	},
	-- Bấm xong công tắc: đèn vừa tắt (DonLop) tự sáng lại một nhịp, ma đứng trong phòng. Công tắc quạt, cầu dao tầng:
	-- đèn quanh đó tắt phụt DarkSeconds rồi sáng lại, ma đứng đó
	Relight = {
		DelaySeconds = 1.4,
		Distances = { 10, 13, 7, 16, 5 },
		-- quanh hướng đang nhìn: người chơi quay tới đâu có chỗ trống trong khung hình thì ma hiện ở đó
		Angles = { 0, 15, -15, 30, -30 },
		TurnWaitSeconds = 5,    -- công tắc sát tường: chờ trong tối tới khi người chơi quay ra chỗ có chỗ trống
		LampRange = 22,         -- stud: đèn quanh người chơi bị chớp khi công tắc không gắn đèn riêng
		DarkSeconds = 0.7,
		BlinkSeconds = 0.2,     -- tối thêm một nhịp để ma biến mất
		WaitSeconds = 2.5,      -- đèn sáng chờ người chơi nhìn thấy ma tối đa bấy nhiêu
		LookDot = 0.7,
		ShowSeconds = 0.6,      -- từ lúc nhìn thấy
		Brightness = 2,
		FaceColor = Color3.fromRGB(255, 244, 220),
	},

	-- File the records: đang xếp hồ sơ thì có bước chân đi tới, dừng sau lưng; xong thì cửa gần nhất sập lại
	Shelf = {
		DelaySeconds = 2.5,
		StepFrom = 18,          -- stud: bước đầu cách lưng bấy nhiêu (có tường thì gần hơn)
		StepTo = 3,             -- stud: bước cuối
		Steps = 7,
		StepSeconds = 0.62,
		StepVolumeFrom = 0.3,   -- to dần theo từng bước: phòng hẹp vẫn nghe ra là đang tới gần
		StepVolumeTo = 1.6,
		DoorDelaySeconds = 0.5,
		DoorRange = 45,
		DoorSlamSeconds = 0.18,
		DoorHoldSeconds = 8,    -- đóng tối đa bấy nhiêu giây rồi tự mở về như thật
		DoorReopenRange = 9,    -- stud: người chơi tới gần thì cửa tự mở
		DoorReopenSeconds = 1.2,
	},
	-- Đang bẻ khoá: gõ từ bên trong, càng nhiều chốt ăn càng dồn; đủ 3 chốt thì im
	Knock = {
		DelaySeconds = 1.2,
		Inside = 1.5,           -- stud: tiếng gõ ở phía bên kia cửa
		GapByPins = { 2.4, 1.3, 0.6 }, -- giây giữa hai lần gõ khi đã ăn 0, 1, 2 chốt
	},
	-- Khoá vòi cuối xong: mọi vòi tự mở, chảy nước đen (không dùng nước đỏ: dễ bị xem là máu)
	Taps = {
		DelaySeconds = 1.5,
		FlowSeconds = 5,
		Range = 45,
		StreamLength = 1.4,
		StreamTop = 0.32,       -- stud: miệng vòi thật cao hơn Attachment MiengVoi bấy nhiêu
		StreamWidth = 0.1,
		SprayRate = 60,
	},
	-- Vừa rút chìa: đèn xe tự bật, còi kêu, bóng người đứng trong luồng đèn
	Bike = {
		DelaySeconds = 0.9,
		ShowSeconds = 2,
		LampHeight = 2.4,       -- stud: trên trục bánh trước
		LampForward = 0.4,
		FigureSpots = {         -- (lệch ngang, cách đèn) stud: thử lần lượt, lấy chỗ trống đầu tiên (hàng xe đối diện hay chắn)
			Vector2.new(0, 14), Vector2.new(3, 14), Vector2.new(-3, 14), Vector2.new(0, 10), Vector2.new(3, 10),
			Vector2.new(-3, 10), Vector2.new(0, 6.5), Vector2.new(0, 4.5),
		},
		LightColor = Color3.fromRGB(255, 240, 205),
		LightBrightness = 8,
		LightRange = 45,
		LightAngle = 70,
	},
	-- Kéo cầu dao xong: đèn pha tắt từng cột, cột cuối chớp lại, mỗi lần chớp bóng người gần hơn. Sau đó đèn tắt luôn
	Flood = {
		OffGapSeconds = 1.1,
		DarkSeconds = 1.6,
		FarDistance = 26,       -- stud: lần đầu bóng người cách cột đèn bấy nhiêu, theo hướng rọi
		NearDistance = 6,
		Approach = { 1, 0.55, 0.2 }, -- phần quãng đường còn lại tới người chơi ở mỗi lần chớp
		LookWaitSeconds = 5,    -- chờ người chơi nhìn về phía đó tối đa bấy nhiêu giây
		LookDot = 0.6,
		FlashSeconds = 0.35,
		FlashBoost = 5,         -- đèn chớp sáng gấp bấy nhiêu cho nổi bóng người
		FlashGapSeconds = 0.75,
	},
	-- Tắt tủ điện rồi loa vẫn rè và thì thầm tới khi thu micro
	Speakers = {
		DelaySeconds = 2.5,
		MaxSeconds = 180,
		MicroStep = 5,
	},
	-- Thu micro: đèn sân khấu tắt, bật lên thấy bóng người, tắt lần nữa là mất
	Stage = {
		LampRange = 45,
		DarkSeconds = 0.45,
		ShowSeconds = 0.8,
		-- Vị trí tính từ node micro (X: dọc sân khấu, +Z: phía khán giả)
		Spot = Vector3.new(-1.3, 0, -3.4), -- sau bàn chủ toạ, giữa hai ghế
		LightFrom = Vector3.new(-1.3, 13, 12),
		LightColor = Color3.fromRGB(255, 235, 200),
		LightBrightness = 6,
		LightRange = 40,
		LightAngle = 40,
	},
}

Config.Scare = {
	Enabled = true,
	Model = "Ghost",              -- tên model trong ReplicatedStorage/ScareModels
	SanityLoss = 5,               -- mỗi lần bị hù
	StartGraceSeconds = 60,       -- vào đêm bấy nhiêu giây mới bắt đầu hù (0 → 60 theo GDD ch.6 P0, Thành 15/12: phút đầu là pha Nghỉ)
	CooldownSeconds = 120,        -- (240 → 120, 28/12) mỗi người: hai lần hù thấy ma cách nhau ít nhất bấy nhiêu giây (90 → 240, 13/12: mỗi đêm 2–3 lần)
	MaxPerNight = 8,              -- mỗi người mỗi đêm tối đa bấy nhiêu lần hù thấy ma (4 → 3, 13/12; 3 → 5, Thành 17/12; 5 → 8, 28/12); gương gài vẫn bỏ qua giới hạn
	QuietAfterChaseSeconds = 20,  -- (45 → 20, 28/12) (13/12, GDD mục 8) hết bị dí bấy nhiêu giây mới được hù (mọi kiểu)
	MinGapSeconds = 30,           -- (13/12) hai lần hù bất kì (tiếng động lừa hay thấy ma) cách nhau ít nhất bấy nhiêu giây
	QuietMonsterDistance = 25,    -- (40 → 25, 28/12) stud: quái thật gần hơn thì không hù (đang căng sẵn); đang bị dí cũng không
	ShowSeconds = 1.3,            -- quái hiện bấy nhiêu giây rồi biến mất
	FaceLightBrightness = 4.4,    -- đèn lạnh rọi mặt ma (2.2 → 4.4, 28/12)
	FaceLightFlicker = 1,         -- độ sáng lúc đèn chớp tối (0.5 → 1, 28/12)

	-- Mở cửa thường (Thành 28/12 bật lại, số cũ 02/12): người vừa mở cửa có DoorChanceFirst bị hù nếu đêm nay chưa bị
	-- kiểu này lần nào, bị rồi thì DoorChance. Vẫn tính vào MaxPerNight và theo MinGapSeconds, nhưng có DoorCooldownSeconds
	-- riêng thay cho CooldownSeconds (28/12: trước đó khoá cửa hé 4 phút mỗi lần). Không hù ở cửa sổ và cửa sát khu an toàn.
	DoorScare = true,             -- false: tắt hù mở cửa thường
	DoorChanceFirst = 0.6,
	DoorChance = 0.25,            -- (0,1 → 0,2 → 0,25, 28/12)
	DoorCooldownSeconds = 180,    -- (240 → 180, 28/12) hai lần hù mở cửa cách nhau ít nhất bấy nhiêu giây. Đếm riêng: không khoá các kiểu hù khác
	DoorStandSeconds = 1.5,       -- mở cửa thường: quái chỉ đứng yên bấy nhiêu giây rồi biến mất
	DoorSeenWaitSeconds = 3,      -- DoorStandSeconds chỉ tính từ lúc ma vào khung hình; chờ tối đa bấy nhiêu giây, không nhìn thì ma mất
	DoorSanityLoss = 0,           -- mở cửa thường không trừ sanity (cửa hé, gương vẫn trừ SanityLoss)
	DoorOpenerRange = 9,
	DoorBehind = 4,               -- stud: quái đứng phía bên kia khung cửa, cách tâm cửa bấy nhiêu
	DoorLunge = 2.5,              -- (không còn dùng: cửa hé giờ lao thẳng vào camera, xem GrabSeconds)
	GrabSeconds = 1.5,            -- (Thành 02/12) cửa hé: quái lao vào camera rồi bám mặt, lắc người chơi bấy nhiêu giây
	TurnSeconds = 0.25,           -- ma lại gần (Sighting.Approach): camera quay về phía ma bấy nhiêu giây rồi ma mới lao vào
	GrabShake = 2.5,              -- độ: lắc camera lúc bị quái bám (6 → 2,5: nhẹ hơn)
	SoundSeconds = 3,             -- âm hù (giật mình, thì thầm) kéo dài tối đa bấy nhiêu giây rồi tắt dần
	-- Mở cửa thường: quái biến mất thì nghe tiếng cười tại chỗ đó (âm 3D, chỉ máy người bị hù)
	LaughSound = "rbxassetid://7491116690", -- Creator Store "Creepy Laugh (Female)", 2,8 giây
	LaughVolume = 1,
	LaughSeconds = 3,             -- cười tối đa bấy nhiêu giây rồi tắt dần

	-- Gương (Thành 02/12): part tag ScareMirror hoặc tên Guong. Hết StartGraceSeconds, gài 1 gương ngẫu nhiên (mỗi lúc
	-- chỉ 1 gương gài): đèn phòng đó (đèn tag PowerGrid/FlickerLight gần nhất phía mặt soi, trong MirrorLampRange)
	-- chớp tắt. Ai đứng trong MirrorRange nhìn vào gương gài (lệch tối đa MirrorLookAngle độ) liên tục MirrorLookSeconds
	-- là chắc chắn bị hù (bỏ qua cooldown, giới hạn mỗi đêm), xong gương hết gài, đèn sáng lại bình thường.
	-- Hù xong MirrorRearmSeconds mới gài gương khác (ưu tiên gương khác gương vừa hù). Gương không gài: đèn bình thường.
	MirrorScare = true,
	MirrorRearmSeconds = 300,     -- giây thật: hù gương xong bao lâu mới gài gương tiếp (5 phút)
	MirrorDarkSeconds = 1.5,      -- (Thành 02/12) hù gương: đèn tắt hẳn bấy nhiêu giây rồi mặt quái mới hiện trong gương
	MirrorLampRange = 18,
	MirrorRange = 10,
	MirrorLookAngle = 30,
	MirrorLookSeconds = 0.8,
	MirrorDoorRange = 15,         -- (Thành 17/12) hù gương: cửa có KhoaKhiHuGuong cùng phòng trong bấy nhiêu stud tự đóng, khoá suốt cảnh hù

	-- Cửa hé (Thành 02/12): cả server mỗi lúc chỉ 1 cửa hé, cạnh 1 người chơi bất kì (cửa bản lề đang đóng, không khoá,
	-- cách người đó AjarMinRange–AjarRange stud, trước mặt, nhìn thấy; chỉ máy người đó thấy). Mọi cánh hé được quanh
	-- người đó tính chung 1 lần gieo (Thành 16/12): gieo xong thì mọi cánh trong AjarRange quanh họ AjarRetrySeconds
	-- sau mới gieo lại; trúng thì hé 1 cánh ngẫu nhiên trong cụm. Người đó đi xa quá AjarLeaveRange thì cửa khép lại,
	-- cửa hé chuyển sang chỗ khác. Người đó mở cửa ấy ra là bị hù (quái lao vào mặt); hù xong AjarCooldownSeconds
	-- mới có cửa hé tiếp. Không hé trong StartGraceSeconds đầu đêm.
	AjarScare = false,            -- (28/12) tắt hù cửa hé; true: bật lại
	AjarChanceBase = 0.05,        -- (Thành 16/12) tỉ lệ mỗi lần gieo lúc đầu đêm và ngay sau mỗi lần có cửa hé
	AjarChanceStep = 0.05,        -- mỗi lần gieo trượt cộng thêm bấy nhiêu…
	AjarChanceMax = 0.3,          -- …tối đa bấy nhiêu (5% → 10% → … → 30% sau 5 lần trượt)
	AjarRange = 60,               -- (16 → 28 → 60, Thành 15/12) cách cửa bấy nhiêu stud là cửa có thể hé: đi bộ 12 stud/giây
	AjarMinRange = 45,            -- (6 → 45) … và ít nhất bấy nhiêu: cửa hé khi người chơi còn đi bộ ~4–5 giây mới tới
	                              -- (giữ ≤ StreamingMinRadius 64 để cánh cửa chắc chắn đã tải về máy người chơi)
	AjarLeaveRange = 80,          -- (40 → 80) người giữ cửa hé đi xa hơn bấy nhiêu stud thì cửa khép lại, hé chỗ khác
	AjarDegrees = 15,             -- (10 → 15) độ hé
	AjarCooldownSeconds = 300,    -- giây thật: hù cửa hé xong bao lâu mới có cửa hé tiếp (5 phút)
	AjarRetrySeconds = 60,        -- mỗi người: cụm cửa vừa gieo bấy nhiêu giây sau mới gieo lại
	AjarSafeZoneMargin = 6,       -- (Thành 17/12) cửa trong hoặc cách khu an toàn (part tag SafeZone) ≤ bấy nhiêu stud: không hé

	-- (13/12) Hù tự gieo: mỗi CheckSeconds, người nào đủ điều kiện thì gieo tỉ lệ của từng kiểu.
	CheckSeconds = 5,
	AloneRange = 20,              -- stud: thở sau gáy chỉ khi không có đồng đội nào trong bấy nhiêu stud
	-- Tiếng động lừa (không có ma, không trừ sanity): sột soạt bụi cây, bước chân đi theo, thở sau gáy kiểu "None".
	-- Giới hạn riêng, không tính vào MaxPerNight.
	LightMaxPerNight = 3,
	LightCooldownSeconds = 120,
	-- Sột soạt ngoài trời: người chơi đang đi trên RustleMaterials hoặc có bụi cây (tag BuiCay) trong RustleMaxRange.
	-- Âm phát ở bụi cây sau lưng hoặc bên cạnh (không có bụi tag thì ở một điểm trên cỏ phía sau).
	RustleChance = 0.12,
	RustleMaterials = { "Grass", "LeafyGrass" },
	RustleMinRange = 8,
	RustleMaxRange = 15,
	RustleSnapChance = 0.5,       -- còn lại là kiểu sột soạt lướt qua
	RustleSnapPause = 1.2,        -- kiểu gãy cành: gãy cành, im bấy nhiêu giây rồi nghe chạy xa dần
	RustleRunAway = 14,           -- stud: tiếng chạy đi xa bấy nhiêu
	RustleRunSeconds = 2.5,
	-- Bước chân đi theo (trong toà): lặp lại bước của người chơi, trễ FollowLag; người chơi dừng thì bước thêm một bước
	-- sau FollowStopLag rồi im. Người chơi quay nhìn về phía tiếng bước thì tắt ngay.
	FollowChance = 0.08,
	FollowMinSpeed = 4,           -- stud/giây: chỉ gieo khi người chơi đang đi
	FollowSeconds = 8,            -- đi theo ít nhất bấy nhiêu giây, hết thì chờ người chơi dừng lại
	FollowMaxSeconds = 15,
	FollowDistance = 6,           -- stud sau lưng
	FollowStride = 5,             -- stud: người chơi đi được bấy nhiêu thì có một bước giả
	FollowLag = 0.22,
	FollowStopLag = 0.6,
	-- Thở sau gáy (trong toà, một mình, không đang giữ E / mini game): tiếng thở sau đầu to dần. Quay lại trong
	-- BreathWindowSeconds (lệch quá BreathTurnAngle độ so với lúc đầu) thì theo kiểu đã gieo:
	--   Behind: ma ngay sau lưng. Front: sau lưng trống, mọi âm nền tắt; quay lên trước (lệch dưới BreathBackAngle)
	--   thì ma hiện trước mặt. None: không có gì (tính là tiếng động lừa, không trừ sanity).
	-- Không quay lại: tiếng thở tắt dần kèm tiếng thì thầm.
	BreathChance = 0.1,
	BreathBehindChance = 0.4,
	BreathFrontChance = 0.4,      -- còn lại là None
	BreathSanityLoss = 3,
	BreathWindowSeconds = 8,      -- (5 → 8, 28/12)
	BreathRampSeconds = 2.5,      -- tiếng thở to dần trong bấy nhiêu giây
	BreathTurnAngle = 110,
	BreathBackAngle = 60,
	BreathFrontWaitSeconds = 6,   -- kiểu Front: chờ người chơi quay lên trước tối đa bấy nhiêu giây
	BreathSilenceSeconds = 1,     -- kiểu None: âm nền tắt bấy nhiêu giây
	BreathClearance = 4,          -- stud: sau lưng (và trước mặt với kiểu Front) phải trống bấy nhiêu, không thì không gieo
	BreathBehindDistance = 2.5,
	BreathFrontDistance = 3,
	BreathShowSeconds = 0.7,      -- ma ở lại bấy nhiêu giây kể từ lúc vào khung hình rồi tan
	BreathSeenWaitSeconds = 3,    -- chờ ma vào khung hình tối đa bấy nhiêu giây, không thì mất
}

-- Bóng ma ngẫu nhiên trong lúc chơi (28/12; Monsters/SightingService + client Monsters/SightingFx). Không trừ sanity.
-- Vẫn theo StartGraceSeconds, MinGapSeconds, QuietAfterChaseSeconds, QuietMonsterDistance của Config.Scare.
Config.Sighting = {
	Enabled = true,
	CheckSeconds = 5,             -- mỗi bấy nhiêu giây gieo một lượt cho người đủ điều kiện
	-- Giới hạn chung của cảnh chỉ thấy ma: Far, Window, Cross và Behind, Relight (Config.TaskScare)
	MaxPerNight = 5,
	CooldownSeconds = 120,        -- (180 → 120, 28/12)
	SeenWaitSeconds = 4,          -- chờ chỗ ma đứng vào khung hình tối đa bấy nhiêu giây rồi mới hiện; không nhìn tới thì bỏ cảnh
	CrowdRange = 30,              -- stud: người khác đang gặp cảnh trong tầm này thì chỗ đó chưa có cảnh mới
	CryGirlRange = 45,            -- stud: bé gái khóc ở gần hơn thì không gieo
	SeeDegrees = 28,              -- độ: hướng nhìn lệch ma dưới mức này là đang nhìn thấy
	Angles = { 0, 10, -10, 20, -20 }, -- độ: hướng tìm chỗ đứng so với hướng nhìn

	-- Far, Window, Cross: mỗi người mỗi cảnh một lần một đêm
	Far = {
		Chance = 0.15,
		HoldSeconds = 14,         -- SeenWaitSeconds + MaxSeconds
		MinRange = 25,            -- (35 → 25, 28/12: có chỗ trong toà nhà)
		MaxRange = 50,
		MaxSeconds = 10,          -- tồn tại đủ bấy nhiêu giây kể từ lúc hiện (12 → 10, 28/12)
		SeeSeconds = 10,          -- nhìn tổng cộng bấy nhiêu giây thì tan; bằng MaxSeconds: nhìn vào không làm ma tan sớm
		NearRange = 15,           -- stud: lại gần hơn thì tan (20 → 15, 28/12)
		FadeSeconds = 0.4,
		Whisper = false,
	},
	Window = {
		Chance = 0.15,
		HoldSeconds = 17,         -- SeenWaitSeconds + MaxSeconds
		MinRange = 8,
		MaxRange = 28,
		LookDot = 0.6,
		Outside = { 2.5, 4, 6 },  -- stud: ma đứng cách mặt kính, thử lần lượt tới khi có chỗ trống
		MaxDrop = 12,             -- stud: mặt đất thấp hơn tâm kính tối đa bấy nhiêu (chỉ tầng 1)
		FaceAboveSill = 1.2,      -- stud: mặt ma cao hơn mép dưới kính ít nhất bấy nhiêu
		MaxSeconds = 12,
		SeeSeconds = 2,
		NearRange = 7,
		FadeSeconds = 0.25,
		Whisper = true,
		AngleOnly = true,         -- chỉ xét góc nhìn, không xét vật chắn
	},
	Cross = {
		Chance = 0.15,
		HoldSeconds = 7,          -- SeenWaitSeconds + lúc lướt
		MinRange = 10,
		MaxRange = 35,
		LookDot = 0.85,
		Behind = 4,               -- stud: ma lướt phía sau khung cửa
		HalfPath = 6,             -- stud: mỗi bên khung cửa
		Speed = 20,               -- stud/giây
	},
	-- Ma đứng xa trước mặt. Đang bị nhìn thì đứng im, quay đi thì nó chạy lại gần, đủ gần thì lao vào mặt.
	-- Tính vào Config.Scare.MaxPerNight, CooldownSeconds
	Approach = {
		Chance = 0.15,
		HoldSeconds = 29,         -- SeenWaitSeconds + MaxSeconds + cú lao
		Distances = { 55, 50, 45, 40, 35, 30, 25 }, -- stud: chỗ hiện ra, thử xa trước; hành lang ngắn thì gần hơn
		MaxSeconds = 20,          -- không tới kịp trong bấy nhiêu giây thì tan
		SpeedOverRun = 1,         -- stud/giây: nhanh hơn Config.Stamina.RunSpeed bấy nhiêu
		ReachRange = 8,           -- stud: gần tới mức này thì jumpscare
		ScreenMargin = 0.06,      -- phần màn hình tính thêm ngoài mép, để không thấy ma trượt ở rìa
		RepathSeconds = 0.4,      -- tìm lại đường vòng quanh tường, vật cản
		FadeSeconds = 0.4,
	},

}

Config.Lighting = {
	FlickerStepSeconds = 0.08,    -- nhịp đổi sáng/tắt khi đèn chập chờn
	FlickerOnChance = 0.6,        -- xác suất đèn sáng ở mỗi nhịp chập chờn
	-- Đèn theo task (TaskLightService, tag DenTheoTask): công tắc được bốc mà chưa tắt thì đèn sáng rõ hơn lúc dựng
	-- map để người chơi thấy phòng đang bật đèn; tắt xong thì tối hẳn
	TaskLampOnBrightness = 1.8,   -- nhân Brightness của Light
	TaskLampOnRange = 1.3,        -- nhân Range của Light
}

-- Sự kiện cúp điện (Services/Night/EventDirector). Mỗi đêm cúp đúng một lần, chỉ ở các khu đêm đó đi được.
-- Sửa ở trạm của đêm (Model tag EventStation, Event = PowerFix, Attribute Building): 1 người giữ cầu dao
-- (Role Breaker), 1 người thay cầu chì (Role Fuse). Chơi một mình thì tự kéo cầu dao rồi thay cầu chì.
Config.PowerOut = {
	-- Khung giờ có thể cúp (phút game, 60 = 1h): bốc ngẫu nhiên một khung rồi một phút trong khung
	Windows = { { 60, 135 }, { 225, 240 } } :: { { number } },
	WarnSeconds = 5,              -- loa báo trước bấy nhiêu giây thật rồi mới cúp
	FixDeadlineSeconds = 240,     -- quá 4 phút thật chưa sửa xong thì các khu đó tối tới sáng
	BreakerHoldSeconds = 2,       -- giữ E bấy nhiêu giây để kéo cầu dao xuống
	BreakerLatchSeconds = 15,     -- cầu dao tự bật lại sau bấy nhiêu giây (chơi một mình thì giữ tới khi sửa xong)
	FuseSeconds = 40,             -- tổng thời gian giữ E thay cầu chì; thả tay vẫn giữ tiến độ
	FuseMinigame = "MG13",        -- mini game thay cầu chì (Sửa tủ điện); Config.Task.Minigame.Enabled = false thì giữ E FuseSeconds
	ByNight = {
		[1] = { Zones = { 1, 2 }, Station = "06" },
		[2] = { Zones = { 2, 3 }, Station = "24" },
	} :: { [number]: { Zones: { number }, Station: string } },
}

-- Điểm danh (Services/Night/EventDirector, chốt 20/12). Chỉ Đêm 2, tới mốc thì loa báo (giống cúp điện), quái bị cất
-- (MonsterAI "Suppressed") và đồng hồ dừng. Mỗi người còn sống đứng vào một ô điểm danh (tag EventStation,
-- Event = RollCall, Role = Slot; ô đặt gần căng tin 33). Đủ người thì xong sớm; hết giờ ai chưa đứng vào ô thì bị
-- jumpscare và mất sanity. Người đang gục được bỏ qua. Đồng hồ tới mốc lúc đang cúp điện thì chờ sửa xong mới điểm danh.
Config.RollCall = {
	MinuteByNight = { [2] = 180 } :: { [number]: number }, -- phút game điểm danh (3h); đêm không có thì không điểm danh
	Seconds = 90,             -- ✻ giây thật để chạy tới ô điểm danh (60 → 90, Tiến 25/12: từ tòa 12 đi bộ mất 60 giây)
	SanityLoss = 25,          -- ✻ sanity mất khi không đứng vào ô lúc hết giờ
	ScareDistance = 6,        -- stud: chỗ quái hù hiện ra trước mặt người bị phạt
	ScareHoldSeconds = 5,     -- giữ chỗ bấy nhiêu giây để cảnh hù khác không chen vào lúc quái lao ra
	DoneNoticeSeconds = 5,    -- HUD báo kết quả bấy nhiêu giây
}

-- Luồng một đêm (NightDirector, C1)
Config.Night = {
	WaitPlayersSeconds = 30, -- đã có người vào mà chờ quá bấy nhiêu giây chưa đủ thì bắt đầu với số người đang có
	FullStartSeconds = 5,    -- đủ người thì rút thời gian chờ còn bấy nhiêu giây (HUD đếm ngược)
	StartDelaySeconds = 0,   -- bốc task xong chờ bấy nhiêu giây (đọc bảng task ở nhà 41) rồi đồng hồ mới chạy, quái mới ra
	-- (Tiến 25/12) Đêm có số riêng thì thắng StartDelaySeconds. Đêm 1: đủ cho năm câu mở đầu (Config.Story.Intro)
	StartDelayByNight = { [1] = 26 } :: { [number]: number },
	SpawnSpread = 3,         -- đầu đêm đưa mọi người về SpawnLocation, đứng cách nhau bấy nhiêu stud
	NoneAtGateWins = false,  -- chờ Design (câu hỏi 4): hết giờ mở cổng mà không ai ở cổng thì thắng hay thua
	MonsterByNight = { [1] = "Guard", [2] = "Guard" } :: { [number]: string },
	-- Theo đêm (Attribute Dem trên vật, dạng "1" hoặc "1,2"; không có Attribute thì dùng mọi đêm, chuỗi rỗng thì tắt):
	--   SpawnLocation: đêm nào chỉ bật chỗ spawn có Dem chứa đêm đó (Đêm 1 nhà bảo vệ 41, Đêm 2 căng tin 33)
	--   Part tag TaskBoard: bảng giao task chỉ mở ở đêm có trong Dem (41 cho Đêm 1, 33 cho Đêm 2)
	--   Part tag ChanKhu: tường chặn khu, chỉ chặn (CanCollide) ở đêm có trong Dem, đêm khác cho đi qua
	ChanKhuTag = "ChanKhu",
	-- (Thành 17/12) Kết thúc kiểu "chạy về nhà an toàn" (thay cho mở cổng 6h) ở các đêm này:
	--   đồng hồ tới RunHomeMinute (chỉ khi không bị khoá thiếu task) thì mọi Guard trên map dí người gần nhất
	--   (mỗi người tối đa 1 Guard), HUD báo chạy về nhà an toàn. Mọi người còn sống vào khu an toàn bất kỳ
	--   (41, 42, 33...) thì thắng, cả nhóm mở đêm sau. Tới 6h: ai trong khu an toàn thì sống sót và mở đêm sau,
	--   ai ở ngoài coi như thua; không ai về tới thì thua.
	RunHomeByNight = { [1] = true } :: { [number]: boolean },
	RunHomeMinute = 300,         -- 5h
	RunHomeAssignSeconds = 1,    -- mỗi bấy nhiêu giây gán lại Guard cho người chưa bị dí
	-- (Thành 17/12) Guard ra muộn: xong đủ AfterTasks task của đêm thì thả thêm một con trên tuyến của khu Zone
	-- (khu riêng không có task, chỉ dùng cho con này). Đêm 1: Guard sân cờ (tuyến Khu4_Dem1_SanCo) sau 2 task.
	LateSpawns = {
		[1] = { { Zone = 4, AfterTasks = 2 } },
		-- (Tiến 30/12) Đêm 2 thêm hai con: khu 5 (phía bắc: 18, 36, trạm điện 24) sau task đầu, khu 6 (phía đông: 25, 27,
		-- 28, 30, 32) sau 4 task. Chơi một mình chỉ có 4 task nên không gặp con thứ hai
		[2] = { { Zone = 5, AfterTasks = 1 }, { Zone = 6, AfterTasks = 4 } },
	} :: { [number]: { { Zone: number, AfterTasks: number } } },
	-- (Tiến 19/12) Đêm có boss (thay cho mở cổng 6h): từ BossAssemblyMinute (xong hết task thì đồng hồ nhảy tới đây,
	--   Config.Clock.JumpOnAllDoneByNight) mọi người tập hợp ở khu an toàn BossAssemblyZone. Mọi người còn sống đều
	--   tới thì vào đánh boss ngay; tới 6h thì đi luôn với ai còn sống (chống AFK). Thắng boss: thắng đêm "BossWin",
	--   thưởng thêm (PayrollService); thua cả MaxAttempts lượt: thua đêm "BossLost". Thiếu task thì đồng hồ khoá 5h
	--   như mọi đêm (báo động, quái dí tới chết).
	BossByNight = { [2] = true } :: { [number]: boolean },
	BossAssemblyMinute = 330,    -- 5h30
	BossAssemblyZone = "33",     -- SafeZoneId chỗ tập hợp (bảng task Đêm 2)
}


-- Chế độ Studio: không có teleport data thì dùng các số này
Config.Dev = {
	Night = 1,
	Players = 2,
	TasksMinOverride = nil :: number?, -- ép số task tối thiểu khi test; nil thì theo Config.Task.MinByNight
	TaskCount = nil :: number?,        -- ép số task bốc khi test (lấy N task đầu); nil thì đủ quota
	TaskSeed = nil :: number?,         -- ép seed bốc task để chạy lại đúng một ván (seed in trong Output)
	ItemSeed = nil :: number?,         -- ép seed đồ rơi đầu đêm (seed in trong Output, dòng [Item])
	Admins = { 11733592815, 11733507041, 11733517005, 11733655796 } :: { number }, -- UserId được dùng lệnh debug ngoài Studio (Team Test, server thật)
}

Config.Interaction = {
	DefaultRange = 8, -- tạm: khoảng cách giữ E nếu spec không ghi MaxDistance
	MinigameEarlySeconds = 0.25, -- mini game: chấp nhận kết quả đến sớm hơn mốc tối thiểu bấy nhiêu giây (lệch giờ mạng)
	MinigameSendDelay = 0.1,     -- client tạm: gửi "Done" trễ hơn mốc tối thiểu bấy nhiêu giây
}

Config.TaskHighlight = {
	SeeThroughRange = 60, -- stud: node có Attribute VienXuyenTuong = true thì viền vàng thấy xuyên tường trong bán kính này
	TeammateScale = 0.6, -- viền hồng của việc đồng đội đang cầm chỉ hiện trong SeeThroughRange × số này (60 × 0,6 = 36 stud)
}

Config.Door = {
	HoldSeconds = 0,          -- (0,5 → 0, Thành 02/12) bấm E là đóng/mở, không cần giữ
	SwingDegrees = 90,        -- góc mở cửa bản lề
	AnimSeconds = 0.4,        -- thời gian chạy animation đóng/mở
	BreachAnimSeconds = 0.15, -- quái phá xong thì cửa bật mở nhanh
}

Config.Furniture = {
	BlockHeight = 6,        -- stud: khối vô hình trên mặt bàn, ghế, giường; cao hơn người là đủ
	FootprintPadding = 0,   -- stud mỗi phía: nới bề ngang khối nếu vẫn đứng được ở mép đồ
	NamePrefixes = { "Ban", "Ghe", "Giuong" }, -- tên Model bắt đầu bằng các chữ này thì chặn
	MaxFootprint = 9,       -- stud: món rộng hơn thì không trùm một khối (bộ bàn ghế có dù, ghế vòng ở chòi): tách từng món con, khối liền thì bỏ
}

Config.Minimap = {
	SpeedMult = 0.5, -- đang giữ M xem sơ đồ thì tốc độ nhân bấy nhiêu (Presentation/Minimap, MovementService)
}

-- Nhạc nền ambience theo đêm, quái ở gần, trận boss và lobby (Presentation/AmbienceMusic, LobbyAudio)
Config.Music = {
	Volume = 0.3, -- (Tiến 30/12) nhân vào mọi bài nhạc nền, cả sảnh; tiếng hù và tiếng động không đổi

	LobbyFadeInSeconds = 2, -- lobby: mờ vào êm
	LobbyFadeOutSeconds = 1.2, -- lobby: nhỏ dần khi xe khởi hành sang đêm

	-- Nhạc nền chính theo đêm (phát ngẫu nhiên có khoảng lặng kiểu Minecraft)
	InitialDelaySeconds = { 8, 18 }, -- chờ bấy nhiêu giây sau khi đêm chạy rồi mới bật bài chính đầu tiên
	GapSeconds = { 25, 55 }, -- khoảng lặng ngẫu nhiên giữa hai bài chính
	MainFadeInSeconds = 3,
	MainFadeOutSeconds = 1.2, -- mờ ra nhanh khi bị quái tới gần / vào boss / hết đêm cắt ngang

	-- Nhạc khi có quái ở gần (hysteresis + giữ thêm một lúc sau khi đã đi đủ xa rồi mới tắt cho mượt)
	MonsterEnterRange = 65, -- stud: quái vào trong tầm này (hoặc đang bị dí) thì bật nhạc quái gần
	MonsterExitRange = 85, -- stud: ra xa hơn tầm này mới bắt đầu đếm thời gian rời đi
	MonsterLingerSeconds = 6, -- giữ nhạc thêm bấy nhiêu giây sau khi đã đứng đủ xa rồi mới mờ tắt
	MonsterFadeInSeconds = 1.5,
	MonsterFadeOutSeconds = 3.5,
	AfterMonsterGapSeconds = { 12, 25 }, -- nhạc quái gần tắt xong nghỉ một chút rồi mới quay lại nhạc chính

	-- Trận boss Shade
	BossFadeInSeconds = 2,
	BossFadeOutSeconds = 2.5,

	CheckSeconds = 0.25, -- nhịp kiểm tra khoảng cách quái
}

-- Phát cốt truyện Tiểu đội 9 (Tiến 25/12; client Presentation/Story và Presentation/StoryScreen). Câu chữ ở
-- Defs/StoryDefs. Chỉ hiện chữ và tiếng: không đổi quái, task, đồng hồ hay sanity.
Config.Story = {
	Enabled = true,
	GapSeconds = 0.8,             -- nghỉ giữa hai câu
	EchoGapSeconds = 20,          -- ✻ hai tiếng vọng của đêm cũ cách nhau ít nhất bấy nhiêu giây
	QuietAfterChaseSeconds = 4,   -- ✻ đang bị dí thì câu truyện chờ, hết dí bấy nhiêu giây mới nói tiếp
	PanelWaitSeconds = 45,        -- đang mở sổ, bảng giao ca, mini game thì chờ, lâu nhất bấy nhiêu giây
	ClueRange = 40,               -- ✻ stud: xong bước có manh mối thì ai trong tầm này thấy chữ
	LateMinutes = 3,              -- vào muộn hơn phút game này thì không phát lại thẻ đầu đêm và băng chú Tư
	CardSeconds = 3,              -- thẻ đầu đêm
	CaughtSeconds = 3,            -- câu khi bị bắt, hiện sau cảnh bắt
	-- Giọng máy tạm cho câu chưa có file (StoryDefs.Voices)
	EchoVoiceVolume = 0.45,       -- ✻ tiếng vọng nhỏ hơn lời nói thật
	VoiceExtraSeconds = 2,        -- giọng đọc chưa xong thì giữ chữ thêm tối đa bấy nhiêu giây
	PrepareVoiceSeconds = 12,     -- trong trận boss: cách nhau bấy nhiêu giây tạo sẵn một câu của màn kết
	-- Điểm danh xong bấy nhiêu giây thì loa gọi thêm Lê Hoài An; người vừa bị phạt thì chờ lâu hơn cho qua cảnh hù
	RollCall = { DelaySeconds = 2, MissedDelaySeconds = 5, NameSeconds = 2, NoAnswerSeconds = 3 },
	Intro = {
		Nights = { [1] = true } :: { [number]: boolean }, -- đêm có màn mở đầu; cần StartDelayByNight của đêm đó
		FadeSeconds = 0.5,
		SkipHoldSeconds = 0.8,
	},
	-- Màn kết khi thắng boss. Tổng khoảng 35 giây; server chờ thêm ExtraResultSeconds (NightProgress) để bảng tổng kết
	-- bên dưới vẫn đủ thời gian đọc trước khi về lobby
	Ending = {
		DelaySeconds = 0.8,
		FadeSeconds = 1,
		CallSeconds = 1.1,        -- gọi tên tới lúc đáp
		AnswerSeconds = 0.9,      -- đáp xong tới tên kế
		LastCallSeconds = 3,      -- An chần chừ bấy nhiêu giây rồi mới đáp
		LastAnswerSeconds = 2,
		DismissSeconds = 6,
		LogSeconds = 6.6,
		CardSeconds = 2.5,
		ExtraResultSeconds = 36,
	},
}

-- THAY khối Config.Boss + phần Config.Shade… cũ (shadeFor, Config.Shade1..4) trong src/shared/Config.lua bằng khối dưới đây
-- (vẫn đặt TRƯỚC dòng "-- Không cho phép service ghi vào config (chỉ đọc)"). Không sửa dòng nào khác.

-- Trận boss Shade (Nam · Services/Night/BossService). Số gốc theo bản thiết kế của Sang ("Trận boss Shade kho 27"),
-- Nam chốt lại 17/12 (khó hơn). ✻ là số đề xuất, chỉnh sau playtest. Bảng 4 số là theo số người vào trận 1 / 2 / 3 / 4.
Config.Boss = {
	FightSeconds = 240,             -- ✻ đồng hồ trận 4:00 (3:00 → 5:00, Nam 19/12; 5:00 → 4:00, góp ý 20/12; 4:00 → 4:30, 21/12; 4:30 → 4:00, Tiến 29/12)
	GuideSeconds = 25,              -- ✻ lượt đầu: bảng cách chơi hiện bấy nhiêu giây, xong đồng hồ trận và lịch cắt đèn mới chạy
	MaxAttempts = 2,                -- lượt đầu + đánh lại 1 lần (Nam chốt 17/12)
	RetryDelaySeconds = 5,          -- thua lượt đầu: chờ bấy nhiêu giây rồi đưa cả nhóm về cửa đánh lại
	TickSeconds = 0.1,
	-- (Tiến 30/12) Trong trận hết sanity là chết thật, rời trận (trước đó sanity không xuống dưới 25 nên không ai chết).
	-- Bị bắt mất 15 ngay rồi −1 mỗi 2 giây nằm (Config.Knockdown), nên vào trận dưới mức này thì được nâng lên bằng mức này
	StartSanity = 80,               -- ✻ (Tiến 30/12)
	LightRadius = 22,               -- ✻ stud: bán kính vùng sáng mỗi đèn (ngang), Shade không vào
	SwitchGlowRange = 20,           -- ✻ stud: đến gần hộp cầu dao bấy nhiêu thì viền của hộp mới hiện (BossHUD, Tiến 30/12)

	UniformsNeed = { 3, 5, 7, 10 }, -- ✻ tổng số bộ cả nhóm phải mang, theo số người trong trận 1–4 (cũ 3 bộ mỗi người, Tiến 29/12)
	MaxCarry = 3,                   -- mỗi người mang tối đa bấy nhiêu bộ (MaxCarry × số người phải >= UniformsNeed)
	-- ✻ hệ số tốc độ người chơi (đi lẫn chạy) suốt trận khi mang 0 / 1 / 2 / 3 bộ (góp ý 20/12: nhanh hơn cho hợp cỡ map,
	-- mang nặng bớt chậm; cũ { 1, 0.85, 0.70, 0.55 })
	CarrySpeed = { 1.1, 1.05, 1.0, 0.95 },
	DropOnDown = 1,                 -- ✻ gục thì rơi bấy nhiêu bộ tại chỗ, số còn lại về chỗ cũ (góp ý 20/12, chỉnh lại cho 2+ người)
	DropRadius = 4,                 -- stud: bộ rơi tại chỗ nằm quanh chỗ gục trong bán kính này
	PickHoldSeconds = 1,            -- ✻ giữ E nhặt 1 bộ
	PickRange = 8,
	ExtraOnFloor = 1,               -- ✻ gói trên sàn = số bộ cả nhóm còn thiếu + 1

	-- ✻ số cụm đồ bị ám theo nấc Shade 0–3 (chọn ngẫu nhiên trong Model có BossHauntable; Tiến 30/12, cũ 4 suốt trận)
	HauntCount = { 4, 5, 6, 6 },
	HauntViewRange = 30,            -- ✻ stud: nhìn vào cụm đồ trong tầm này thì nó rung
	HauntLookAngle = 20,            -- ✻ độ: hướng nhìn lệch tâm cụm đồ tối đa (cộng thêm góc nửa cụm đồ)
	HauntSeconds = 1,               -- cứ nhìn vào cụm đồ đang rung liên tục bấy nhiêu giây thì ma nữ lao ra
	HauntShake = 0.35,              -- stud: biên độ rung ngang
	HauntTilt = 6,                  -- độ: biên độ nghiêng khi rung
	HauntSoundId = "rbxassetid://9125661443", -- tiếng lạch cạch lúc rung (Nam chọn 17/12)
	HauntSoundVolume = 0.8,
	HauntDownDelay = 2,             -- giây từ lúc ma lao ra tới lúc gục (khớp ScareFx "Door": lao tới + Scare.GrabSeconds)
	HauntSafeFromSpawn = 20,        -- stud: không chọn cụm đồ gần chỗ đứng đầu trận

	CutFirstWarnSeconds = 20,       -- ✻ đợt cắt đèn đầu báo lúc 0:20 trận…
	CutIntervalSeconds = 70,        -- ✻ …rồi mỗi 70 giây (50 → 70, cân bằng 21/12: 3 đợt thay 4, báo không chồng nhau) một đợt (đợt phải tắt xong trước khi hết giờ)
	CutWarnSeconds = 50,            -- ✻ báo trước (60 → 50, 21/12)
	CutOffSeconds = 15,             -- ✻ tắt, cầu dao khoá (30 → 15, cân bằng 21/12)
	WarnBlinkPerSecond = 1.6,       -- đèn sắp bị cắt chớp chậm
	CutCount = { 1, 1, 2, 2 },      -- ✻ (cũ { 2, 2, 3, 4 }, dễ hơn 29/12) số đèn bị cắt mỗi đợt (sảnh gấp đôi, 11 đèn có cầu dao)
	-- Vùng sáng (góp ý 20/12, thay cầu dao bật tắt): mỗi đèn có cầu dao là một vùng, thanh tiến độ 0–1. Giữ E vặn
	-- thì thanh lên; thả ra thì thanh giữ nguyên (Tiến 30/12, trước đó tụt chậm). Thanh từ ZoneLitAt trở lên thì vùng
	-- sáng và sáng luôn. Đợt cắt đèn chỉ tắt tạm CutOffSeconds rồi tự sáng lại; bị Shade ăn thì mới phải vặn lại từ
	-- đầu. Mở cổng = cả nhóm đủ quân trang + cùng lúc đủ ZonesToWin vùng sáng
	SwitchHoldSeconds = { 4, 5, 6, 6 }, -- ✻ giây vặn thanh từ 0 lên đầy (cũ { 6, 8, 10, 10 }, dễ hơn 29/12)
	ZonesToWin = { 2, 4, 5, 6 },    -- ✻ số vùng phải sáng cùng lúc để mở cổng, theo số người 1–4 (Tiến 30/12; trước đó { 3, 4, 5, 6 }, và { 2, 3, 3, 4 } hôm 29/12 dễ quá)
	ZoneLitAt = 0.7,                -- thanh từ mức này trở lên thì vùng có đèn
	GateSafeDepth = 1.5,            -- ✻ stud: bước qua cửa chắn của cổng đang mở bấy nhiêu là thoát (Tiến 30/12)
	SelfReviveSeconds = { 15, 20, 30, 30 }, -- ✻ nằm bò tự đứng dậy sau bấy nhiêu giây
	DarkPointSpacing = 6,           -- stud: lưới điểm lượn của Shade trên sàn sảnh boss
	ShadeWanderRatio = 0.55,        -- ✻ lượn = 55% tốc độ đuổi
	ShadeSightRange = { 20, 24, 28, 32 }, -- ✻ thấy người trong tối trong bấy nhiêu stud thì đuổi, theo nấc Shade 0–3
	ShadeLightStareSeconds = 5,     -- ✻ người đứng trong đèn: Shade đứng ngoài mép nhìn bấy nhiêu giây rồi về lượn

	-- Càng gần mở cổng thì trận càng khó (Tiến 30/12; trước đó nấc chỉ tính theo số bộ, và mọi nấc chậm hơn người chạy).
	-- Tiến độ = trung bình của (số bộ cả nhóm đang mang / số bộ cần) và (số vùng đang sáng / số vùng cần).
	-- Nấc 0 lúc đầu, nấc 1 từ 1/3 tiến độ, nấc 2 từ 2/3, nấc 3 khi cổng mở; mất bộ hay mất đèn thì xuống nấc.
	-- Nấc 0–2: Shade nhanh dần (Config.Shade_<nấc>), nhìn xa hơn, ăn đèn nhanh hơn, thêm đồ bị ám. Nấc 3: chậm lại nhưng không sợ sáng.
	-- Người chơi chạy 22 / 21 / 20 / 19 stud/giây khi mang 0 / 1 / 2 / 3 bộ.
	-- Nấc cuối (cổng mở) Shade đi xuyên được vùng sáng nên phải chậm hơn người mang 3 bộ (19), không thì hết đường thoát
	-- (Tiến 30/12, cũ 21). MonsterAI còn nhân tối đa 1,023 khi đã xong hết task (Monster.TaskScaling): 17 → 17,4
	ShadeSpeed = { 18.7, 19.6, 20.4, 17 }, -- ✻ stud/giây lúc đuổi, theo nấc (bản khó cũ 20 / 21,6 / 21,4 / 21,1; bản 29/12 18,7 / 19,3 / 19 / 18,6)
	-- Hù từ xa (Nam 20/12): người trong tầm này (và Shade thấy được) là khoá người + hù ngay. Clip Hù (Shade_Hu) lao
	-- ~10 stud tới trước (Shade phóng to ×1,15 ngày 20/12, cao 7,5; trước là 8,7), nên tầm 12 thì mặt Shade dừng
	-- cách mắt người bị bắt ~2 stud (vừa khung hình)
	ShadeScareRange = 12,           -- ✻
	ShadeEatSeconds = { 6, 5, 4, 4 }, -- ✻ Shade đứng ở mép vùng sáng một đèn bấy nhiêu giây thì đèn bị ăn, theo nấc Shade 0–3…
	ShadeEatEdge = 4,               -- ✻ …"mép" = từ LightRadius - 1 tới LightRadius + bấy nhiêu stud
	ShadeEatFlickerSeconds = 1.5,   -- đèn chập bấy nhiêu giây rồi tắt (gạt cầu dao lúc này thì cứu được)
	PickNoise = 40,                 -- ✻ stud: nhặt quân trang phát tiếng ồn bán kính này (NoiseService), Shade tới xem
	FlashlightBaitRange = 45,       -- ✻ stud: bật đèn pin ở chỗ tối thì Shade thấy từ xa bấy nhiêu và dí
	FlashlightBaitCooldown = 3,
	FlashlightFlickRange = 15,      -- ✻ stud: Shade gần bấy nhiêu thì đèn pin chập chờn…
	FlashlightFlickEvery = 1.2,     -- …mỗi bấy nhiêu giây
	BeamRange = 30,                 -- ✻ stud: rọi đèn pin thẳng vào Shade trong tầm này…
	BeamAngle = 12,                 -- ✻ …lệch tối đa bấy nhiêu độ…
	BeamSeconds = 1,                -- …liên tục bấy nhiêu giây thì Shade khựng
	BeamStunSeconds = 2,            -- ✻ Shade khựng bấy nhiêu giây, hết khựng thì lao vào người vừa rọi
	BeamCooldown = 6,               -- giây: mỗi người rọi khựng được 1 lần mỗi bấy nhiêu giây
	BeamSanityLoss = 8,             -- ✻ sanity mất mỗi lần rọi khựng Shade
	CutFlashlightFlicks = 3,        -- đợt cắt đèn: đèn pin cả nhóm chập bấy nhiêu lần liền (mỗi lần Flashlight.FlickSeconds)
}

-- Shade_<nấc>: loại quái MonsterAI cho trận boss (nấc 0–2 theo tiến độ, 3 lúc cổng mở). MonsterAI đọc qua tuning như Guard.
local function shadeFor(level: number)
	local boss = Config.Boss
	local chase = boss.ShadeSpeed[level + 1]
	return {
		PatrolSpeed = math.floor(chase * boss.ShadeWanderRatio * 10 + 0.5) / 10,
		ChaseStartSpeed = chase,  -- không tăng tốc dần
		ChaseSpeed = chase,
		AlertSeconds = 0.3,
		SightRange = boss.ShadeSightRange[level + 1],
		SightAngle = 220,
		InstantRange = boss.ShadeSightRange[level + 1], -- trong tầm là đuổi ngay
		LoseTrackSeconds = 3,
		LoseQuietSeconds = 2,     -- ✻ mất dấu (người vào vùng sáng): đứng 2 giây rồi lượn tiếp
		CatchQuietSeconds = 5,
		CatchRange = boss.ShadeScareRange, -- hù từ xa (MonsterAI đọc qua tuning)
		BlockedStareSeconds = boss.ShadeLightStareSeconds,
		AgentRadius = 1,
		AgentHeight = 6.5,
		PatrolAgentRadius = 1.5,
	}
end
for level = 0, #Config.Boss.ShadeSpeed - 1 do
	(Config :: any)[`Shade_{level}`] = shadeFor(level)
end
-- Không cho phép service ghi vào config (chỉ đọc)
local function deepFreeze<T>(t: T): T
	for _, v in t :: any do
		if type(v) == "table" and not table.isfrozen(v) then
			deepFreeze(v)
		end
	end
	return table.freeze(t :: any) :: any
end

return deepFreeze(Config)
