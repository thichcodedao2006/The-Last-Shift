--!strict
-- Mẫu task (Kế hoạch random task, 03/11). Task không gắn cố định vào toà:
--   - Mẫu (MauTask) là cách làm: gồm những bước nào, mỗi bước loại gì. Khai báo ở file này.
--   - Nhóm ứng viên (Nhom, ví dụ KhoaVoi_37) là một chỗ cụ thể trên map đủ vật để làm hết các bước.
--     Builder đặt TaskNode mang MauTask, Nhom, Dem, Step, ItemIndex, Kieu, HoldGiay, ChonNgauNhien,
--     KeyId, On, Building, Zone (World Contract). Nhom = "*" là bước chung ở nhà bảo vệ 41.
--   - Đầu đêm TaskPicker bốc nhóm theo seed và quota (Config.Task), TaskService bật node được bốc.
-- Mỗi bước mang giá trị mặc định theo "Nhóm task Đêm 1" (09/11): Hold, Minigame, Rhythm, Noise. Node trên map
-- ghi HoldGiay, Kieu, NenGiay, NoiseRadius/On thì node thắng; nhóm mới chỉ cần MauTask, Nhom, Step là chạy.
-- Mini game tắt (Config.Task.Minigame.Enabled = false) thì bước mini game giữ E MinigamePlaceholderSeconds giây.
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
	Hold: number?,          -- số giây giữ E (node có HoldGiay thì theo node)
	Minigame: string?,      -- loại mini game "MG1"…"MG12" (node có Kieu thì theo node, trừ bước Lockpick)
	Rhythm: number?,        -- canh nhịp: số giây (node có NenGiay thì theo node)
	Noise: number?,         -- bước ồn: bán kính stud (node có NoiseRadius hoặc On thì theo node)
	Lockpick: boolean?,     -- bẻ khoá cửa (Thành 02/12): mini game của bước thắng Kieu/HoldGiay/ActionText trên node;
	OpensDoor: boolean?,    -- cửa (VatPath, node MoDauDem) đóng và khoá từ đầu đêm, xong bước thì mở (Đêm 2: Kiểm kê kho)
}

export type TaskTemplate = {
	Name: string,              -- tên task, HUD ghép thêm toà: "Khoá vòi · Toà 37"
	Kind: "Chain" | "Loose",   -- Chuỗi: mở từng bước · Riêng lẻ: mở mọi bước cùng lúc
	Side: boolean?,            -- task phụ (ngoài trời); quota chia chính/phụ
	After: string?,            -- khoá luồng: mẫu phải xong trước trong cùng đêm (Đêm 2: B chờ A, D chờ C).
	                           -- Đêm không bốc mẫu đó thì task này mở từ đầu
	Steps: { Step },           -- chỉ số = Step trên node
}

-- 7 mẫu Đêm 1 theo "Nhóm task Đêm 1" (09/11). Mã GD: O01 ThuChiaXe, T01 KhoaVoi, T02 DonLop, O02 TatDenPha,
-- T03 DongKhoi, T04 CatHoSo, T05 TatLoa
local Tasks: { [string]: TaskTemplate } = {
	-- O01 · rút chìa 3 trong 6 xe ở bãi xe 44, mang về treo đúng móc ở tủ chìa 41 (bước chung)
	ThuChiaXe = {
		Name = "Thu chìa xe",
		Kind = "Chain",
		Side = true,
		Steps = {
			{ Type = "Pickup", Text = "Rút chìa xe", Item = "ChiaXe", Hold = 0.5 },
			{ Type = "Deliver", Text = "Treo chìa lên móc", Item = "ChiaXe", Minigame = "MG4" },
		},
	},
	-- T01 · vặn khoá 3 trong 4 vòi đang rỉ
	KhoaVoi = {
		Name = "Khoá vòi nước rỉ",
		Kind = "Loose",
		Steps = {
			{ Type = "Repeat", Text = "Khoá vòi", Minigame = "MG1" },
		},
	},
	-- T02 · đóng 4 cửa sổ, xoá 2 bảng, tắt đèn 2 phòng
	DonLop = {
		Name = "Dọn lớp học",
		Kind = "Loose",
		Steps = {
			{ Type = "Repeat", Text = "Đóng cửa sổ", Hold = 0.5 },
			{ Type = "Repeat", Text = "Xoá bảng", Minigame = "MG3" },
			{ Type = "Repeat", Text = "Tắt đèn", Hold = 0.5 },
		},
	},
	-- O02 · mở hộp điện rồi kéo cầu dao tắt đèn pha
	TatDenPha = {
		Name = "Tắt đèn pha",
		Kind = "Chain",
		Side = true,
		Steps = {
			{ Type = "Hold", Text = "Mở hộp điện", Hold = 1 },
			{ Type = "Hold", Text = "Kéo cầu dao", Minigame = "MG5" },
		},
	},
	-- T03 · bẻ khoá 4 cửa lớp đang bị khoá (trước 02/12: đóng và khoá 4 cửa đang mở), thay 2 bình chữa cháy
	DongKhoi = {
		Name = "Dọn dẹp dãy nhà", -- trước 02/12: "Đóng khối nhà"
		Kind = "Loose",
		Steps = {
			{ Type = "Repeat", Text = "Bẻ khoá cửa lớp", Minigame = "MG8", Lockpick = true },
			{ Type = "Repeat", Text = "Thay bình chữa cháy", Minigame = "MG6" },
		},
	},
	-- T04 · bẻ khoá cửa phòng (cửa đóng và khoá sẵn), vào gom 2 chỗ hồ sơ, xếp lên kệ
	-- (trước 02/12: lấy chìa ở 41 → gom hồ sơ → xếp → khoá cửa; Thành đổi khoá cửa ở cuối thành bẻ khoá ở đầu)
	CatHoSo = {
		Name = "Cất hồ sơ",
		Kind = "Chain",
		Steps = {
			{ Type = "Hold", Text = "Bẻ khoá cửa", Minigame = "MG8", Lockpick = true },
			{ Type = "Pickup", Text = "Gom hồ sơ", Item = "HoSo", Hold = 0.5 },
			{ Type = "Deliver", Text = "Xếp hồ sơ", Item = "HoSo", NoSprint = true, Minigame = "MG7" },
		},
	},
	-- T05 · task tầm trung: bẻ khoá cửa chính, lấy chìa, mở phòng máy, tủ loa canh nhịp 18 giây (gây ồn 40 stud), thu micro
	-- (trước 02/12: khoá cửa chính ở bước cuối; Thành đổi thành bẻ khoá cửa chính ở bước đầu)
	TatLoa = {
		Name = "Tắt loa hội trường",
		Kind = "Chain",
		Steps = {
			{ Type = "Hold", Text = "Bẻ khoá cửa chính", Minigame = "MG8", Lockpick = true },
			{ Type = "Pickup", Text = "Lấy chìa phòng máy", TakesKey = true, Hold = 0.5 },
			{ Type = "Hold", Text = "Mở phòng máy", NeedsKey = true, Hold = 1 },
			{ Type = "Hold", Text = "Tắt tủ loa", Rhythm = 18, Noise = 40 },
			{ Type = "Hold", Text = "Thu micro", Hold = 0.5 },
		},
	},
	-- Đêm 2 · A ★ Dò radio trực ban, nhà ăn 21 (Task Workflow Đêm 2). Bước 3 gây ồn và gọi Lính gác khỏi kho 27.
	-- Bước 2 dò sóng: mini game MG9 (MinigameUI/Tune)
	DoRadio = {
		Name = "Dò radio trực ban",
		Kind = "Chain",
		Steps = {
			{ Type = "Hold", Text = "Bật máy phát", Rhythm = 20 },
			{ Type = "Hold", Text = "Dò sóng", Minigame = "MG9" },
			{ Type = "Hold", Text = "Phát lệnh gọi lính gác", Hold = 3, Noise = 40 },
			{ Type = "Hold", Text = "Ghi tin vào sổ trực", Hold = 1 },
		},
	},
	-- Đêm 2 · B ★ Kiểm kê kho 27, mở khi A xong (khoá luồng làm ở bước sau).
	-- Bước 2 và 3 đếm thùng: mini game MG12 (MinigameUI/Count), mỗi gian một lần; node bốc 1 chỗ (ChonNgauNhien = 1)
	KiemKe = {
		Name = "Kiểm kê kho",
		Kind = "Chain",
		After = "DoRadio",
		Steps = {
			{ Type = "Hold", Text = "Mở cửa kho", Rhythm = 20, OpensDoor = true },
			{ Type = "Hold", Text = "Đếm thùng gian A", Minigame = "MG12" },
			{ Type = "Hold", Text = "Đếm thùng gian B", Minigame = "MG12" },
			{ Type = "Hold", Text = "Xếp thùng TĐ9 lên kệ", Minigame = "MG7" },
		},
	},
	-- Đêm 2 · C ★ Soát hồ sơ quân trang, kho 30 (Task Workflow Đêm 2). Chuỗi có chìa: chìa treo ở tủ chìa trạm gác 42
	-- (node bước chung Nhom = "*"), KeyId đặt trên node của nhóm SoatHoSo_30. Bước 5 kéo chuông: ồn 40 stud, dụ
	-- Người giữ phòng (Intruder) khỏi phòng TĐ9 KTX 25 (IntruderAI, Part tag IntruderGuardPost).
	SoatHoSo = {
		Name = "Records check",
		Kind = "Chain",
		Steps = {
			{ Type = "Pickup", Text = "Take the storehouse 30 key", TakesKey = true, Hold = 0.5 },
			{ Type = "Pickup", Text = "Collect the records", Item = "HoSo", NeedsKey = true, Hold = 0.5 },
			{ Type = "Deliver", Text = "Shelve the records", Item = "HoSo", NoSprint = true, Minigame = "MG7" },
			{ Type = "Hold", Text = "Check the issue log", Minigame = "MG10" },
			{ Type = "Hold", Text = "Pull the alarm bell", Hold = 2, Noise = 40 },
		},
	},
	-- Đêm 2 · D ★ Dọn phòng TĐ9, KTX 25 tầng 2, mở khi C xong. Người giữ phòng ở trong phòng 203 cho tới khi bị
	-- chuông kho 30 dụ đi. Bước 4: cửa phòng 203 (node MoDauDem) mở sẵn và khoá đầu đêm, xong thì đóng và khoá.
	DonPhong = {
		Name = "Platoon 9 room",
		Kind = "Chain",
		After = "SoatHoSo",
		Steps = {
			{ Type = "Repeat", Text = "Turn off the fans", Hold = 0.6 },
			{ Type = "Repeat", Text = "Fold the blankets", Minigame = "MG11" },
			{ Type = "Hold", Text = "Reset the floor 2 breaker", Rhythm = 20 },
			{ Type = "Hold", Text = "Close the Platoon 9 room", Hold = 1 },
		},
	},
}

-- Tóm tắt mẫu cho HUD. Steps: số vật phải làm ở từng bước (vd Dọn lớp: 4 cửa sổ → 2 bảng → 2 công tắc).
-- Buildings: toà có nhóm ứng viên Đêm 1 (Nhóm task Đêm 1, 09/11); nhóm để dành Đêm 2–3 ghi trong chú thích.
-- Nhóm nào thật sự được bốc ở Đêm 1 do Config.Task.RulesByNight[1].Groups quyết định.
export type Template = { Title: string, Main: boolean, Steps: { number }, Buildings: { string } }

local Templates: { [string]: Template } = {
	ThuChiaXe = { Title = "Thu chìa xe", Main = false, Steps = { 3, 1 }, Buildings = { "44" } },
	KhoaVoi = { Title = "Khoá vòi", Main = true, Steps = { 3 }, Buildings = { "37", "01", "16" } }, -- Đêm 2–3: 17, 33
	DonLop = { Title = "Dọn lớp", Main = true, Steps = { 4, 2, 2 }, Buildings = { "02", "10", "11" } }, -- Đêm 2–3: 32
	TatDenPha = { Title = "Tắt đèn pha", Main = false, Steps = { 1, 1 }, Buildings = { "43", "KTX" } }, -- Đêm 2–3: 26
	DongKhoi = { Title = "Dọn dẹp dãy nhà", Main = true, Steps = { 4, 2 }, Buildings = { "01", "07" } }, -- Đêm 2–3: 10; Đêm 3: 01 Tây
	CatHoSo = { Title = "Cất hồ sơ", Main = true, Steps = { 1, 2, 1 }, Buildings = { "07", "10", "01" } }, -- Đêm 2–3: 12, 30
	TatLoa = { Title = "Tắt loa", Main = true, Steps = { 1, 1, 1, 1, 1 }, Buildings = { "12" } },
	DoRadio = { Title = "Dò radio", Main = true, Steps = { 1, 1, 1, 1 }, Buildings = { "21" } }, -- Đêm 2 · A
	KiemKe = { Title = "Kiểm kê kho", Main = true, Steps = { 1, 1, 1, 1 }, Buildings = { "27" } }, -- Đêm 2 · B
	SoatHoSo = { Title = "Records check", Main = true, Steps = { 1, 2, 1, 1, 1 }, Buildings = { "30" } }, -- Đêm 2 · C
	DonPhong = { Title = "Platoon 9 room", Main = true, Steps = { 4, 3, 1, 1 }, Buildings = { "25" } }, -- Đêm 2 · D
}

-- Mẫu được phép bốc theo đêm (Đêm 3 chưa thiết kế bước).
-- Đêm 2 dùng lại KhoaVoi (KTX B2 17, nhóm KhoaVoi_17)
local NightTemplates: { [number]: { string } } = {
	[1] = { "ThuChiaXe", "KhoaVoi", "DonLop", "TatDenPha", "DongKhoi", "CatHoSo", "TatLoa" },

	[2] = { "DoRadio", "KiemKe", "SoatHoSo", "DonPhong", "KhoaVoi" },

	[3] = {},
}

-- Tên toà hiện trên HUD, tra theo mã toà (Attribute Building). Toà chưa có tên thì HUD ghi "Toà <mã>"
local Buildings: { [string]: string } = {
	["01"] = "Dãy nhà 01",
	["02"] = "Nhà học nhỏ 02",
	["07"] = "Văn phòng GV 07",
	["10"] = "Giảng đường mẫu 10",
	["11"] = "Giảng đường lớn 11",
	["12"] = "Hội trường 12",
	["16"] = "KTX B1 16",
	["17"] = "KTX B2 17",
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
	["KTX"] = "Sân thể thao KTX",
}

return deepFreeze({
	Tasks = Tasks,
	Templates = Templates,
	NightTemplates = NightTemplates,
	Buildings = Buildings,
})
