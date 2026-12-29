--!strict
-- Bảng âm thanh cho Controllers/Presentation/Audio. Bên Audio giao file thì chỉ cần điền Asset.
--   - Asset = "": chưa có file. Controller bỏ qua id đó và cảnh báo một lần, game vẫn chạy bình thường.
--   - Asset là danh sách: mỗi lần phát bốc ngẫu nhiên một file (tiếng bước, tiếng gõ cho đỡ lặp).
--   - File phải là asset mà experience này có quyền dùng; không thì Output báo "không tải được".
-- Thêm âm mới: thêm một dòng vào Sounds rồi gọi Audio.Play2D / PlayAt / Attach với id đó.
-- Thêm âm cho quái: điền vào Monsters theo mã quái (Attribute Kind) và AIState
-- (Patrol | Suspicious | Chase | Catch | Leave).
-- Catch kéo dài CatchScareSeconds (cảnh bị bắt) rồi mới sang Leave, nên Enter.Catch phát được âm lúc bắt.
local DeepFreeze = require(script.Parent.Parent.Util.DeepFreeze)

export type Sound = {
	Asset: string | { string }, -- "rbxassetid://…", hoặc danh sách để bốc ngẫu nhiên
	Region: { number }?, -- { giây đầu, giây cuối }: chỉ phát đoạn này của file (nhiều câu thoại chung một file)
	Volume: number?, -- mặc định 1
	Looping: boolean?, -- mặc định false: phát một lần rồi tự dọn
	Group: string?, -- nhóm âm lượng trong GroupVolumes, mặc định "SFX"
	PitchMin: number?, -- PlaybackSpeed ngẫu nhiên trong [PitchMin, PitchMax]
	PitchMax: number?,
	MinDistance: number?, -- chỉ âm 3D: trong bấy nhiêu stud thì nghe to nhất
	MaxDistance: number?, -- chỉ âm 3D: xa hơn bấy nhiêu stud thì im hẳn; nil = suy giảm mặc định của engine
}

export type MonsterAudio = {
	Loop: { [string]: string }?, -- AIState → id âm lặp gắn trên HumanoidRootPart của quái
	Enter: { [string]: string }?, -- AIState → id âm phát một lần khi quái vừa vào trạng thái đó
	ChaseStinger: string?, -- id âm 2D phát cho người vừa bị quái loại này dí (Attribute ChasedBy)
	CatchStinger: string?, -- id âm 2D hù (jumpscare) phát cho người vừa bị quái loại này bắt (Fx "Caught", CatchCamera)
	LoopAfterTasks: { [string]: number }?, -- AIState → âm lặp chỉ phát khi đêm đã xong ít nhất bấy nhiêu task
}

export type NightMusic = {
	Main: { string }, -- phát ngẫu nhiên theo khoảng nghỉ (kiểu Minecraft)
	NearMonster: { string }, -- chỉ bật khi có quái ở gần
}

-- Giọng thoại (Qwen3-TTS, Tiến 30/12): nhiều câu chung một file, mỗi câu một Region. File gốc: squad9_chu_tu.ogg và
-- squad9_tieng_vong.ogg. Để "" thì StoryDefs đọc bằng giọng máy của Roblox (Voices)
local VOICE_TU = ""
local VOICE_ECHO = ""

local Sounds: { [string]: Sound } = {
	-- Guard
	Guard_Patrol = { Asset = "", Volume = 0.8, Looping = true, Group = "Monster", MinDistance = 5, MaxDistance = 60 },
	Guard_Suspicious = { Asset = "", Volume = 0.8, Looping = true, Group = "Monster", MinDistance = 5, MaxDistance = 60 },
	Guard_Chase = { Asset = "rbxassetid://98400389878280", Volume = 1, Looping = true, Group = "Monster", MinDistance = 5, MaxDistance = 80 }, -- lặp suốt lúc dí
	Guard_Alert = { Asset = "", Volume = 1, Group = "Monster", MinDistance = 5, MaxDistance = 80 }, -- vừa phát hiện (bắt đầu dí), chưa có file
	Guard_Catch = { Asset = "", Volume = 1, Group = "Monster", MinDistance = 5, MaxDistance = 80 }, -- bắt được người, chưa có file

		-- Người chơi
	-- 2D: mình vừa bị dí. File = Mot_GiatMinh trong kho âm thanh (stinger.mp3)
	Stinger_Chase = { Asset = "rbxassetid://109559081037353", Volume = 0.9, Group = "Music" },

	-- Giao diện
	UI_Click = { Asset = "", Volume = 0.6, Group = "UI" },
	-- Nhận việc (Presentation/TaskBoardUI, HUD/TaskCard). TẠM dùng âm có sẵn của Roblox, thay bằng file thật sau
	UI_TaskScribble = { Asset = "rbxasset://sounds/clickfast.wav", Volume = 0.5, Group = "UI", PitchMin = 0.8, PitchMax = 0.9 }, -- vòng mực khoanh dòng trên bảng
	UI_CardIn = { Asset = "rbxasset://sounds/swoosh.wav", Volume = 0.45, Group = "UI" }, -- thẻ NEW TASK trồi lên
	UI_CardToBook = { Asset = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.35, Group = "UI", PitchMin = 0.7, PitchMax = 0.7 }, -- thẻ chạm nút sổ
	-- Màn tổng kết đêm (Presentation/EndTransition). TẠM dùng âm có sẵn, thay bằng file thật sau
	End_Dawn = { Asset = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.4, Group = "UI", PitchMin = 0.5, PitchMax = 0.5 }, -- thắng: bình minh
	End_Fail = { Asset = "rbxassetid://109559081037353", Volume = 0.45, Group = "UI" }, -- thua (tạm dùng file stinger)
	End_Tick = { Asset = "rbxasset://sounds/clickfast.wav", Volume = 0.25, Group = "UI", PitchMin = 1.3, PitchMax = 1.5 }, -- đếm lương
	End_Stamp = { Asset = "rbxasset://sounds/collide.wav", Volume = 0.6, Group = "UI", PitchMin = 0.6, PitchMax = 0.7 }, -- con dấu đập xuống

	-- Kho âm thanh (mã theo trang Kho Âm Thanh). Chưa gọi ở đâu thì chưa kêu.
	-- Ưu tiên 1: âm nền (2D, lặp)
	Nen_DemNgoaiTroi = { Asset = "rbxassetid://123522872269608", Volume = 0.5, Looping = true, Group = "Ambience" },
	Nen_GioNhe = { Asset = "rbxassetid://75804528635937", Volume = 0.4, Looping = true, Group = "Ambience" },
	Nen_PhongTrong = { Asset = "rbxassetid://131152196952540", Volume = 0.4, Looping = true, Group = "Ambience" },
	Drone_KinhDi = { Asset = "", Volume = 0.3, Looping = true, Group = "Ambience" }, -- drone.mp3 chưa upload được

	-- Ưu tiên 1: đồ vật (3D, lặp)
	Vat_QuatTran = { Asset = "rbxassetid://138175101051373", Volume = 0.6, Looping = true, MinDistance = 4, MaxDistance = 30 },
	Vat_DenOng = { Asset = "rbxassetid://103581463308525", Volume = 0.4, Looping = true, MinDistance = 2, MaxDistance = 15 },
	Vat_LuaLo = { Asset = "rbxassetid://77097682387615", Volume = 0.7, Looping = true, MinDistance = 3, MaxDistance = 25 },
	Vat_DienRe = { Asset = "rbxassetid://109031963015631", Volume = 0.5, Looping = true, MinDistance = 2, MaxDistance = 15 },
	Vat_TiviNhieu = { Asset = "rbxassetid://89933708070291", Volume = 0.6, Looping = true, MinDistance = 3, MaxDistance = 30 },
	Vat_TuLoaDien = { Asset = "rbxassetid://85729788527520", Volume = 0.7, Looping = true, MinDistance = 3, MaxDistance = 30 }, -- tủ loa Hội trường (HopCauChi), im khi tắt tủ loa xong
	Vat_NuocNho = { Asset = "rbxassetid://107134834778262", Volume = 0.6, Looping = true, MinDistance = 2, MaxDistance = 20 }, -- vòi rỉ của task Khoá vòi (3D tại vòi)
	

	-- Ưu tiên 2: một lần khi tương tác
	Mot_CuaKeo = { Asset = "rbxassetid://99299851060798", Volume = 1, PitchMin = 0.95, PitchMax = 1.05, MinDistance = 5, MaxDistance = 40 },
	Mot_CuaSat = { Asset = "rbxassetid://92403687663100", Volume = 2, MinDistance = 5, MaxDistance = 50 },
	Mot_CauDao = { Asset = "rbxassetid://138864028623497", Volume = 0.9, MinDistance = 3, MaxDistance = 30 },
	Mot_TiaLua = { Asset = "rbxassetid://90508955104118", Volume = 0.9, MinDistance = 3, MaxDistance = 35 },
	Mot_GiuE_Xong = { Asset = "rbxassetid://75491188043898", Volume = 0.7, Group = "UI" }, -- 2D
	Mot_ThiTham = { Asset = "rbxassetid://132321938133219", Volume = 0.8, MinDistance = 3, MaxDistance = 25 },
	Mot_MoKhoa = { Asset = "rbxassetid://111814498531587", Volume = 1, PitchMin = 0.95, PitchMax = 1.05, MinDistance = 4, MaxDistance = 30 }, -- vặn chìa mở cửa khoá (3D tại cửa)
	Mot_RutChia = { Asset = "rbxassetid://115549157998863", Volume = 0.9, PitchMin = 0.95, PitchMax = 1.05, MinDistance = 3, MaxDistance = 20 }, -- rút chìa khỏi xe (3D tại xe)
	Mot_LayChia = { Asset = "rbxassetid://110345145460929", Volume = 1, PitchMin = 0.95, PitchMax = 1.08, MinDistance = 2, MaxDistance = 15 }, -- lấy chìa: mini game tủ chìa (2D), bảng tin, tủ chìa (3D)
	-- Đèn pin, chỗ trốn (Controllers/Presentation/PlayerAudio): mỗi loại một file dùng cho cả hai chiều
	Mot_DenPin = { Asset = "rbxassetid://80868935794739", Volume = 0.8, PitchMin = 0.97, PitchMax = 1.03, MinDistance = 2, MaxDistance = 15 }, -- bật và tắt đèn pin
	Mot_TuTron = { Asset = "rbxassetid://73994723508931", Volume = 1.5, PitchMin = 0.95, PitchMax = 1.05, MinDistance = 4, MaxDistance = 30 }, -- vào và ra tủ sắt
	Mot_KhoaCua = { Asset = "rbxassetid://122882313060575", Volume = 1, MinDistance = 4, MaxDistance = 30 }, -- giữ E khoá cửa chính Hội trường, thả tay thì ngắt
	Mot_VanVoi = { Asset = "rbxassetid://76929429436928", Volume = 0.8, Looping = true }, -- 2D, lặp khi đang xoay tay van (mini game Vặn)

	-- Đêm 2 · task A Dò radio (nhà ăn 21), task B Kiểm kê kho (kho 27). Nguồn: Creator Store (Nam 14/12).
	-- 3D gắn qua Attribute AmBatDau / AmKhiXong trên node (PlayerAudio); 2D phát trong mini game Tune, Count, Shelf.
	Mot_DeMayPhat = { Asset = "rbxassetid://117904679120583", Volume = 0.9, MinDistance = 3, MaxDistance = 35 }, -- giật dây đề một lần ("engine_on_bad", AK27571)
	-- A1 là canh nhịp 20 giây: dùng bản lặp làm AmBatDau, giật dây liên tục khi đang giữ E, thả tay hay xong bước thì tắt
	Mot_DeMayPhat_Lap = { Asset = "rbxassetid://117904679120583", Volume = 0.9, Looping = true, PitchMin = 0.95, PitchMax = 1.05, MinDistance = 3, MaxDistance = 35 },
	-- B1 cạy cửa kho 27 (canh nhịp 20 giây, lặp khi đang giữ E) ("Door Shake 2", ProSoundEffects)
	Mot_CayCua = { Asset = "rbxassetid://9114152581", Volume = 2, Looping = true, PitchMin = 0.95, PitchMax = 1.05, MinDistance = 5, MaxDistance = 45 },
	-- Cửa kho 27 kéo mở/đóng (Attribute AmCua trên CuaKho_Bac). Tạm dùng file Mot_CuaSat, to hơn và nghe xa hơn;
	-- nên thay bằng tiếng cửa kéo lớn ("sliding metal door", "warehouse door slide")
	Mot_CuaKho = { Asset = "rbxassetid://92403687663100", Volume = 3, PitchMin = 0.8, PitchMax = 0.85, MinDistance = 12, MaxDistance = 80 },
	Vat_MayPhat = { Asset = "rbxassetid://83031465221433", Volume = 0.7, Looping = true, MinDistance = 4, MaxDistance = 40 }, -- A1 xong: máy phát chạy lặp tới hết đêm ("engine_generator_loop_02", pewziier)
	Vat_RadioRe = { Asset = "rbxassetid://131562964387986", Volume = 0.5, Looping = true }, -- 2D, MG9: rè nhỏ dần khi gần đúng sóng ("radio_static_loop", coolguyVicaso)
	Mot_RadioGiong = { Asset = "rbxassetid://77520422800595", Volume = 0.9 }, -- 2D, MG9 bắt được sóng ("ForgeGUI Audio", Carlos_192100)
	Mot_BamMic = { Asset = "rbxassetid://9117159106", Volume = 0.7, MinDistance = 3, MaxDistance = 25 }, -- A3 bắt đầu: bấm mic ("Old Radio Click On Off Tuning Buzz 5", ProSoundEffects, 14,6 giây)
	Mot_LoaThongBao = { Asset = "rbxassetid://9117778763", Volume = 3, MinDistance = 15, MaxDistance = 80 }, -- A3 xong: loa phát lệnh gọi lính gác ("Police Radio 19", ProSoundEffects). File rất nhỏ (RMS 0,02): đã để âm lượng tối đa, vẫn nhỏ thì thay file
	Mot_VietSo = { Asset = "rbxassetid://135232107264478", Volume = 0.8, MinDistance = 2, MaxDistance = 15 }, -- A4 bắt đầu: ghi sổ trực ("pencil writing", NickPC87)
	Mot_GachPhan = { Asset = "rbxassetid://9117189686", Volume = 0.8 }, -- 2D, MG12 đếm đúng một thùng ("Paint Canvas 7", ProSoundEffects)
	Mot_DatThung = { Asset = "rbxassetid://9113579530", Volume = 0.9 }, -- 2D, MG7 xếp đúng ngăn ("Box Slide Cardboard Rub 11", ProSoundEffects)
	Mot_BamSai = { Asset = "rbxassetid://742272572", Volume = 0.5, Group = "UI" }, -- 2D, MG12 và MG7 bấm sai ("Wheel Of Fortune Wrong Answer Buzzer", SimasTube19)
	-- Đêm 2 · Tắt quạt (KTX 16, 18, 28) và Tắt bếp (nhà ăn 21), Tiến 14/12. File của group SE370_4 (15/12)
	Mot_CongTac = { Asset = "rbxassetid://79459469768548", Volume = 0.8, MinDistance = 2, MaxDistance = 15 }, -- bắt đầu tắt quạt: bấm công tắc ("light switch click")
	Mot_DayNoi = { Asset = "rbxassetid://138406038254912", Volume = 0.8, MinDistance = 3, MaxDistance = 20 }, -- bắt đầu đậy nồi ("pot lid place")
	Mot_KhoaGas = { Asset = "rbxassetid://107302927302624", Volume = 0.8, MinDistance = 3, MaxDistance = 20 }, -- bắt đầu khoá van gas ("gas valve turn")
	Vat_HoiNoi = { Asset = "rbxassetid://102771042522149", Volume = 0.5, Looping = true, MinDistance = 3, MaxDistance = 20 }, -- nồi sôi bếp 21 (AmThanh trên HoiNoi), im khi đậy nồi ("boiling water loop")

	-- Đêm 2 · task C Soát hồ sơ (kho 30), task D Dọn phòng TĐ9 (KTX 25). Nguồn: Creator Store, Pro Sound Effects (Claude 15/12, Nam nghe lại).
	-- 3D gắn qua Attribute AmBatDau / AmKhiXong trên node (PlayerAudio); 2D phát trong mini game Papers (MG10), Fold (MG11).
	Mot_ChiaLengKeng = { Asset = "rbxassetid://9113849492", Volume = 2.5, PitchMin = 0.95, PitchMax = 1.05, MinDistance = 2, MaxDistance = 18 }, -- C1 lấy xong chìa kho 30 ở tủ 42 (AmKhiXong) ("Coins Or Keys Jingle 6")
	Mot_ChiaLengKeng_Buoc = { Asset = "rbxassetid://9113849492", Volume = 1.2, PitchMin = 1.05, PitchMax = 1.2, MinDistance = 2, MaxDistance = 15 }, -- mang chìa đi: leng keng theo nhịp bước (PlayerAudio, AudioDefs.Carry.Key)
	Mot_GomHoSo = { Asset = "rbxassetid://9116472221", Volume = 0.9, PitchMin = 0.95, PitchMax = 1.05, MinDistance = 2, MaxDistance = 18 }, -- C2 gom hồ sơ trên bàn ("Map Movement 1", giấy sột soạt)
	Mot_DongDau = { Asset = "rbxassetid://9114026047", Volume = 0.9, PitchMin = 0.96, PitchMax = 1.04 }, -- 2D, MG10 đóng dấu tờ đủ chữ ký ("Date Stamp Big Office Impact 2")
	Mot_LatGiay = { Asset = "rbxassetid://9118094671", Volume = 0.8, PitchMin = 1.05, PitchMax = 1.15 }, -- 2D, MG10 gạt tờ thiếu chữ ký sang bên ("Record Sleeve Pulled Out 8")
	Mot_ChuongBao = { Asset = "rbxassetid://133396060859544", Volume = 1.5, MinDistance = 10, MaxDistance = 90 }, -- C5 kéo chuông báo kho 30 xong (AmKhiXong), nghe xa (gây ồn dụ Intruder). File Nam chọn 15/12
	Mot_CongTac = { Asset = "rbxassetid://129708861232883", Volume = 1, PitchMin = 0.95, PitchMax = 1.05, MinDistance = 2, MaxDistance = 15 }, -- D1 tắt quạt xong (AmKhiXong), file Nam chọn 15/12; quạt im nhờ ImKhiXongNode. Trùng tên với âm công tắc của Tiến (TatQuat): khi gộp giữ một dòng
	Mot_GapChan = { Asset = "rbxassetid://9113534108", Volume = 2.5, PitchMin = 0.9, PitchMax = 1.1 }, -- 2D, MG11 mỗi lần gấp đúng ("Body Pats Cloth Hits 24", tiếng vải phất)
	Mot_CauDao_Giu = { Asset = "rbxassetid://109031963015631", Volume = 0.2, Looping = true, MinDistance = 2, MaxDistance = 12 }, -- D3 đang giữ E cài cầu dao tầng 2 (AmBatDau, lặp): cùng file Vat_DienRe nhưng nhỏ hơn; xong thì Mot_CauDao
	-- Canh nhịp thật (MinigameUI/Rhythm, Kieu = MGCN): mỗi task một cặp âm 2D, gắn qua Attribute AmTrung / AmTrat trên node.
	-- File Nam chọn 15/12. B1 trật (9125426183) tạm, có thể thay file hợp hơn.
	Mot_MayPhat_Trung = { Asset = "rbxassetid://103512494263069", Volume = 1, PitchMin = 0.95, PitchMax = 1.05 }, -- A1 bật máy phát: giật dây đề trúng nhịp
	Mot_MayPhat_Trat = { Asset = "rbxassetid://121015065903312", Volume = 1, PitchMin = 0.95, PitchMax = 1.05 }, -- A1: giật hụt, máy khục khặc tắt
	Mot_CayCua_Trung = { Asset = "rbxassetid://125931088047252", Volume = 1, PitchMin = 0.95, PitchMax = 1.05 }, -- B1 cạy cửa kho 27: xà beng bẩy được
	Mot_CayCua_Trat = { Asset = "rbxassetid://9125426183", Volume = 1, PitchMin = 0.95, PitchMax = 1.05 }, -- B1: xà beng trượt, kim loại va
	Mot_CauDao_Trung = { Asset = "rbxassetid://9125626478", Volume = 1, PitchMin = 0.95, PitchMax = 1.05 }, -- D3 cài cầu dao: cần gạt ăn khớp
	Mot_CauDao_Trat = { Asset = "rbxassetid://112416614144985", Volume = 1, PitchMin = 0.95, PitchMax = 1.05 }, -- D3: tia lửa điện xẹt


	-- Ưu tiên 3: bước chân (3D, một lần mỗi bước)
	Buoc_Gach = { Asset = "rbxassetid://74248045236792", Volume = 0.5, PitchMin = 0.9, PitchMax = 1.1, MinDistance = 3, MaxDistance = 30 },
	Buoc_Co = { Asset = "rbxassetid://87957505329617", Volume = 0.5, PitchMin = 0.9, PitchMax = 1.1, MinDistance = 3, MaxDistance = 25 },
	Buoc_Go = { Asset = "rbxassetid://72457536117914", Volume = 0.5, PitchMin = 0.9, PitchMax = 1.1, MinDistance = 3, MaxDistance = 30 },
	Buoc_Sat = { Asset = "rbxassetid://113039594728428", Volume = 0.5, PitchMin = 0.9, PitchMax = 1.1, MinDistance = 3, MaxDistance = 35 },

	-- Ưu tiên 3: cơ thể và nhạc (2D)
	Than_ThoGap = { Asset = "rbxassetid://137794937623196", Volume = 0.6, Looping = true },
	Than_NhipTim = { Asset = "rbxassetid://83037903718293", Volume = 1.4, Looping = true }, -- chưa cấp quyền cho universe; (0,7 → 1,4, Thành 02/12) to gấp đôi
	Nhac_RuotDuoi = { Asset = "", Volume = 0.6, Looping = true, Group = "Music" }, -- chưa có file

	-- Nhạc nền ambience (Controllers/Presentation/AmbienceMusic và Lobby/Controllers/Presentation/LobbyAudio).
	-- Âm lượng đã cân theo RMS thực tế (so với Nen_GioNhe) để không lấn bước chân / tiếng gõ / thì thầm.
	-- Lobby
	Nhac_Lobby = { Asset = "rbxassetid://130478304096848", Volume = 1.35, Looping = true, Group = "Music" }, -- "you're finally found the secret safe room..." (DistrokidOfficial, 89s)
	-- Quái ở gần (dùng chung Đêm 1 & Đêm 2; CallsDarkness chỉ dùng Đêm 2)
	Nhac_QuaiGan_IntoTheDark = { Asset = "rbxassetid://1840021049", Volume = 0.3, Group = "Music" }, -- "Into the Dark (60)" (APMOfficial, 60s)
	Nhac_QuaiGan_FeelingUneasy = { Asset = "rbxassetid://117508801974613", Volume = 0.22, Group = "Music" }, -- "FEELING UNEASY" (DistrokidOfficial, 156s)
	Nhac_QuaiGan_CallsDarkness = { Asset = "rbxassetid://9038333031", Volume = 0.18, Group = "Music" }, -- "Calls Into the Darkness (B)" (APMOfficial, 83s)
	-- Đêm 1: ambience chính (phát ngẫu nhiên kiểu Minecraft)
	Nhac_Dem1_BetweenPillars = { Asset = "rbxassetid://9045015792", Volume = 0.55, Group = "Music" }, -- "Between The Pillars" (APMOfficial, 120s)
	Nhac_Dem1_IntoTheVoid = { Asset = "rbxassetid://9038128309", Volume = 0.28, Group = "Music" }, -- "Into The Void Drone Mix No Bass" (APMOfficial, 104s)
	Nhac_Dem1_Corridors = { Asset = "rbxassetid://121329066160375", Volume = 0.16, Group = "Music" }, -- "CORRIDORS" (DistrokidOfficial, 293s)
	Nhac_Dem1_EerieAmbience = { Asset = "rbxassetid://9112775414", Volume = 0.45, Group = "Music" }, -- "Eerie Ambience 2 (SFX)" (ProSoundEffects, 64s)
	-- Đêm 2: ambience chính (không gộp với Đêm 1)
	Nhac_Dem2_MajesticPower = { Asset = "rbxassetid://9040208531", Volume = 0.28, Group = "Music" }, -- "Majestic Power (e)" (APMOfficial, 118s)
	Nhac_Dem2_DarkDrone12 = { Asset = "rbxassetid://9043359699", Volume = 0.16, Group = "Music" }, -- "DARK DRONE 12" (APMOfficial, 340s)
	Nhac_Dem2_HollowRumble3 = { Asset = "rbxassetid://9112795583", Volume = 0.32, Group = "Music" }, -- "Hollow Rumble 3 (SFX)" (ProSoundEffects, 123s)
	-- Trận boss Shade
	Nhac_BossShade = { Asset = "rbxassetid://113763933653390", Volume = 0.26, Looping = true, Group = "Music" }, -- "Dark Tension Pulse" (APMOfficial, 153s)

	-- Hù (Monsters/ScareFx, Config.Scare). Asset = "": chưa có file, cảnh hù vẫn chạy, chỉ thiếu tiếng.
	-- Nên có vài bản cho mỗi âm: Asset = { "rbxassetid://…", "rbxassetid://…" } để mỗi lần bốc ngẫu nhiên.
	-- Tiếng động lừa ngoài trời (3D, tại bụi cây sau lưng người chơi)
	Hu_SotSoat = { Asset = "rbxassetid://72655636552868", Volume = 0.8, PitchMin = 0.9, PitchMax = 1.1, MinDistance = 4, MaxDistance = 35 }, -- bụi cây bị gạt qua, 1–2 giây, 3–4 bản
	Hu_GayCanh = { Asset = "rbxassetid://124383381247831", Volume = 1, PitchMin = 0.9, PitchMax = 1.1, MinDistance = 4, MaxDistance = 40 }, -- một tiếng cành khô gãy, dưới 0,5 giây, 3 bản
	Hu_ChayLaKho = { Asset = "rbxassetid://108825927593203", Volume = 0.8, PitchMin = 0.95, PitchMax = 1.05, MinDistance = 4, MaxDistance = 40 }, -- bước chạy xa dần trên lá khô, 2–3 giây, 2 bản
	-- Trong toà (3D, chỉ máy người bị hù)
	-- Đêm 2 · Tắt bếp (nhà ăn 21), Tiến 14/12. Tắt quạt dùng chung Mot_CongTac ở trên (Nam). File của group SE370_4 (15/12)
	Mot_DayNoi = { Asset = "rbxassetid://138406038254912", Volume = 0.8, MinDistance = 3, MaxDistance = 20 }, -- bắt đầu đậy nồi ("pot lid place")
	Mot_KhoaGas = { Asset = "rbxassetid://107302927302624", Volume = 0.8, MinDistance = 3, MaxDistance = 20 }, -- bắt đầu khoá van gas ("gas valve turn")
	Vat_HoiNoi = { Asset = "rbxassetid://102771042522149", Volume = 0.5, Looping = true, MinDistance = 3, MaxDistance = 20 }, -- nồi sôi bếp 21 (AmThanh trên HoiNoi), im khi đậy nồi
	Hu_ThoSauGay = { Asset = "rbxassetid://106550982483270", Volume = 0.9, Looping = true, MinDistance = 1, MaxDistance = 8 }, -- thở chậm sát tai, 3–4 giây, lặp được; khác tiếng khò khè của Intruder
	Hu_ThiThamGan = { Asset = "rbxassetid://76384325816555", Volume = 0.8, MinDistance = 1, MaxDistance = 10 }, -- thì thầm "quay lại đi" khi người chơi không quay lại, 1–2 giây
	Hu_ThoHienMa = { Asset = "rbxassetid://81943713325254", Volume = 1, Group = "Music" }, -- 2D: tiếng hù khi ma hiện ở cảnh thở sau gáy (cả sau lưng và trước mặt); trống thì dùng Hu_Stinger, rồi Stinger_Chase
	-- 2D: tiếng hù lúc bị quái bắt (CatchCamera, AudioDefs.Monsters[Kind].CatchStinger). File của group SE370_4 (21/12)
	Hu_GuardBat = { Asset = "rbxassetid://86923070342123", Volume = 0.75, Group = "Music" }, -- Guard_jumpscare.mp3, 2 giây (1 → 0,75, 21/12: hơi to)
	Hu_IntruderBat = { Asset = "rbxassetid://94605518378854", Volume = 1, Group = "Music" }, -- Intruder_jumpscare.wav, 4,3 giây
	Hu_BuocTheo = { Asset = "rbxassetid://74248045236792", Volume = 0.55, PitchMin = 0.82, PitchMax = 0.9, MinDistance = 3, MaxDistance = 25 }, -- bước chân đi theo sau lưng; tạm dùng file Buoc_Gach hạ pitch, có file riêng thì thay
	Hu_BeKhoc = { Asset = "rbxassetid://132435321200321", Volume = 0.9, Looping = true, MinDistance = 4, MaxDistance = 45 }, -- bé gái khóc trong góc phòng (CryingGirlFx): "soft crying girl idle", boogereater5032, Creator Store, 9,3 giây
	Mot_BongNay = { Asset = "rbxassetid://377958030", Volume = 1, PitchMin = 0.92, PitchMax = 1.05, MinDistance = 6, MaxDistance = 90 }, -- bóng rổ chạm đất (Player/Basketball): "Basketball Bounce", Kloreone, Creator Store
	-- Chữ "LIGHTS OFF" trên bảng (BoardScrawlFx): mỗi nét phát cả hai; nạp sẵn dạng lặp, im tới khi đặt phấn. ProSoundEffects, Creator Store
	Bang_PhanRit = { Asset = { "rbxassetid://9125481048", "rbxassetid://9125480141", "rbxassetid://9125480143" }, Volume = 3, Looping = true, PitchMin = 1.05, PitchMax = 1.3, MinDistance = 8, MaxDistance = 60 }, -- "Nails Scratch Metal": móng cào rít chói 4–6 kHz
	Bang_PhanViet = { Asset = { "rbxassetid://9113781512", "rbxassetid://9113781587" }, Volume = 3, Looping = true, PitchMin = 0.95, PitchMax = 1.1, MinDistance = 6, MaxDistance = 40 }, -- "Chalkboard, Writing": phấn cạ trên bảng
	Hu_ChuongStop = { Asset = "rbxassetid://80024741922347", Volume = 1, Group = "Music" }, -- 2D: tiếng thét "STOP" khi bấm chuông kho quân trang đủ số lần (BellScareFx), 1,5 giây
	-- Cảnh gắn với task Đêm 1 (TaskScareFx). ProSoundEffects, Creator Store; loa và đèn pha dùng lại file có sẵn, nghe xa hơn
	Hu_GoCua = { Asset = { "rbxassetid://9120918417", "rbxassetid://9120918534", "rbxassetid://9120918360" }, Volume = 1.6, PitchMin = 0.85, PitchMax = 0.95, MinDistance = 5, MaxDistance = 40 }, -- "Wood Knock Knocking On Wooden Door"
	Vat_NuocXa = { Asset = "rbxassetid://9120566711", Volume = 1.2, Looping = true, MinDistance = 4, MaxDistance = 40 }, -- "Water In Sink Water Runs In Bathroom Sink 2"
	Hu_CoiXe = { Asset = "rbxassetid://9116500104", Volume = 1, PitchMin = 1.15, PitchMax = 1.2, MinDistance = 6, MaxDistance = 70 }, -- "Mercedes-Benz 280 SL Horn Short Honks 3", nâng pitch cho giống còi xe máy
	Hu_DenPhaTat = { Asset = "rbxassetid://138864028623497", Volume = 1, PitchMin = 0.75, PitchMax = 0.85, MinDistance = 20, MaxDistance = 160 }, -- cùng file Mot_CauDao
	Hu_LoaRe = { Asset = "rbxassetid://131562964387986", Volume = 0.35, Looping = true, MinDistance = 12, MaxDistance = 130 }, -- cùng file Vat_RadioRe
	Hu_LoaThiTham = { Asset = "rbxassetid://132321938133219", Volume = 1.1, Looping = true, PitchMin = 0.85, PitchMax = 0.9, MinDistance = 12, MaxDistance = 130 }, -- cùng file Mot_ThiTham
	-- Ma hiện
	Hu_Stinger = { Asset = "", Volume = 1, Group = "Music" }, -- 2D: tiếng đập khi ma hiện, 1–1,5 giây, cắt sạch khoảng lặng đầu file; trống thì dùng tạm Stinger_Chase
	Hu_MaGao = { Asset = "", Volume = 0.9, PitchMin = 0.95, PitchMax = 1.05, MinDistance = 2, MaxDistance = 30 }, -- 3D tại ma: gào ngắn, méo, khoảng 1 giây
	Hu_MaBienMat = { Asset = "", Volume = 0.8, MinDistance = 2, MaxDistance = 20 }, -- 3D tại ma: âm hút ngược khi ma tan, khoảng 1 giây
	-- Chưa dùng (để sẵn cho ma đuổi, giường KTX, mốc 2 giờ)
	Hu_GiuongSat = { Asset = "", Volume = 0.8, MinDistance = 3, MaxDistance = 25 }, -- giường sắt kẽo kẹt, 1–2 giây
	Hu_MaChay = { Asset = "", Volume = 0.9, Looping = true, MinDistance = 4, MaxDistance = 50 }, -- bước chân trần chạy nhanh, lặp
	Hu_MaRu = { Asset = "", Volume = 0.8, Looping = true, MinDistance = 4, MaxDistance = 60 }, -- tiếng rú lặp khi ma đuổi
	Hu_KenTapHop = { Asset = "", Volume = 0.7, Group = "Ambience" }, -- 2D: kèn tập hợp vang xa, 4–6 giây (dùng kèn, không dùng còi để khỏi lẫn với Guard)
	Hu_BuocDeuXa = { Asset = "", Volume = 0.6, Group = "Ambience" }, -- 2D: cả trung đội bước đều ở xa, 6–10 giây

	-- Lời dẫn mở màn Đêm 1
	VO_MO_01 = { Asset = VOICE_TU, Region = { 0.50, 7.98 }, Volume = 1.5, Group = "Voice" },
	VO_MO_02 = { Asset = VOICE_TU, Region = { 8.50, 14.46 }, Volume = 1.5, Group = "Voice" },
	VO_MO_03 = { Asset = VOICE_TU, Region = { 14.98, 20.88 }, Volume = 1.5, Group = "Voice" },
	VO_MO_04 = { Asset = VOICE_TU, Region = { 21.40, 26.02 }, Volume = 1.5, Group = "Voice" },
	VO_MO_05 = { Asset = VOICE_TU, Region = { 26.54, 33.19 }, Volume = 1.5, Group = "Voice" },
	-- Chú Tư: băng cassette, cuối đêm, gọi tên ở màn kết
	VO_TU_01 = { Asset = VOICE_TU, Region = { 33.71, 56.10 }, Volume = 1.5, Group = "Voice" },
	VO_TU_02 = { Asset = VOICE_TU, Region = { 81.65, 86.83 }, Volume = 1.5, Group = "Voice" },
	VO_TU_03 = { Asset = VOICE_TU, Region = { 87.35, 91.65 }, Volume = 1.5, Group = "Voice" },
	VO_TU_04 = { Asset = VOICE_TU, Region = { 56.62, 68.58 }, Volume = 1.5, Group = "Voice" },
	VO_TU_05 = { Asset = VOICE_TU, Region = { 69.10, 81.13 }, Volume = 1.5, Group = "Voice" },
	VO_TU_06_AN = { Asset = VOICE_TU, Region = { 106.66, 109.11 }, Volume = 1.5, Group = "Voice" },
	VO_TU_06_BAO = { Asset = VOICE_TU, Region = { 92.17, 94.00 }, Volume = 1.5, Group = "Voice" },
	VO_TU_06_KHOA = { Asset = VOICE_TU, Region = { 99.31, 101.54 }, Volume = 1.5, Group = "Voice" },
	VO_TU_06_LUC = { Asset = VOICE_TU, Region = { 94.52, 96.34 }, Volume = 1.5, Group = "Voice" },
	VO_TU_06_MAI = { Asset = VOICE_TU, Region = { 102.06, 103.81 }, Volume = 1.5, Group = "Voice" },
	VO_TU_06_TIN = { Asset = VOICE_TU, Region = { 96.86, 98.79 }, Volume = 1.5, Group = "Voice" },
	VO_TU_06_TUNG = { Asset = VOICE_TU, Region = { 104.33, 106.14 }, Volume = 1.5, Group = "Voice" },
	VO_TU_07 = { Asset = VOICE_TU, Region = { 109.63, 116.36 }, Volume = 1.5, Group = "Voice" },
	VO_TU_08 = { Asset = VOICE_TU, Region = { 116.88, 124.01 }, Volume = 1.5, Group = "Voice" },
	VO_TU_09 = { Asset = VOICE_TU, Region = { 140.85, 146.56 }, Volume = 1.5, Group = "Voice" },
	VO_TU_10 = { Asset = VOICE_TU, Region = { 147.08, 151.67 }, Volume = 1.5, Group = "Voice" },
	-- Bảy người đáp ở màn kết
	VO_CO_AN = { Asset = VOICE_TU, Region = { 137.59, 140.33 }, Volume = 1.3, Group = "Voice" },
	VO_CO_BAO = { Asset = VOICE_TU, Region = { 124.53, 126.36 }, Volume = 1.3, Group = "Voice" },
	VO_CO_KHOA = { Asset = VOICE_TU, Region = { 130.99, 132.60 }, Volume = 1.3, Group = "Voice" },
	VO_CO_LUC = { Asset = VOICE_TU, Region = { 126.89, 128.43 }, Volume = 1.3, Group = "Voice" },
	VO_CO_MAI = { Asset = VOICE_TU, Region = { 133.12, 134.82 }, Volume = 1.3, Group = "Voice" },
	VO_CO_TIN = { Asset = VOICE_TU, Region = { 128.95, 130.47 }, Volume = 1.3, Group = "Voice" },
	VO_CO_TUNG = { Asset = VOICE_TU, Region = { 135.34, 137.07 }, Volume = 1.3, Group = "Voice" },
	-- Tiếng vọng của đêm cũ (_N1 là bản nghẹt của Đêm 1)
	VO_DA_01 = { Asset = VOICE_ECHO, Region = { 0.50, 6.40 }, Volume = 0.9, Group = "Voice" },
	VO_DA_01_N1 = { Asset = VOICE_ECHO, Region = { 146.74, 152.64 }, Volume = 0.7, Group = "Voice" },
	VO_DA_02 = { Asset = VOICE_ECHO, Region = { 6.92, 12.26 }, Volume = 0.9, Group = "Voice" },
	VO_DA_02_N1 = { Asset = VOICE_ECHO, Region = { 153.16, 158.50 }, Volume = 0.7, Group = "Voice" },
	VO_DA_03 = { Asset = VOICE_ECHO, Region = { 12.78, 19.43 }, Volume = 0.9, Group = "Voice" },
	VO_DA_03_N1 = { Asset = VOICE_ECHO, Region = { 159.02, 165.67 }, Volume = 0.7, Group = "Voice" },
	VO_DA_04 = { Asset = VOICE_ECHO, Region = { 19.95, 26.70 }, Volume = 0.9, Group = "Voice" },
	VO_DA_04_N1 = { Asset = VOICE_ECHO, Region = { 166.19, 172.94 }, Volume = 0.7, Group = "Voice" },
	VO_DA_05 = { Asset = VOICE_ECHO, Region = { 27.22, 33.11 }, Volume = 0.9, Group = "Voice" },
	VO_DA_05_N1 = { Asset = VOICE_ECHO, Region = { 173.46, 179.35 }, Volume = 0.7, Group = "Voice" },
	VO_DA_06 = { Asset = VOICE_ECHO, Region = { 33.63, 41.06 }, Volume = 0.9, Group = "Voice" },
	VO_DA_06_N1 = { Asset = VOICE_ECHO, Region = { 179.87, 187.30 }, Volume = 0.7, Group = "Voice" },
	VO_DA_07 = { Asset = VOICE_ECHO, Region = { 41.58, 48.18 }, Volume = 0.9, Group = "Voice" },
	-- Loa sân, bộ đàm
	VO_LOA_01 = { Asset = VOICE_ECHO, Region = { 48.70, 55.54 }, Volume = 1.3, Group = "Voice" },
	VO_LOA_03 = { Asset = VOICE_ECHO, Region = { 56.06, 60.28 }, Volume = 1.3, Group = "Voice" },
	VO_LOA_04 = { Asset = VOICE_ECHO, Region = { 60.80, 65.78 }, Volume = 1.3, Group = "Voice" },
	VO_LOA_05 = { Asset = VOICE_ECHO, Region = { 66.30, 69.84 }, Volume = 1.3, Group = "Voice" },
	VO_LOA_06 = { Asset = VOICE_ECHO, Region = { 70.36, 79.34 }, Volume = 1.3, Group = "Voice" },
	-- Trận boss
	VO_BAO_01 = { Asset = VOICE_ECHO, Region = { 79.86, 85.18 }, Volume = 1.5, Group = "Voice" },
	VO_LAY_AN = { Asset = VOICE_ECHO, Region = { 113.02, 117.02 }, Volume = 1.3, Group = "Voice" },
	VO_LAY_BAO = { Asset = VOICE_ECHO, Region = { 85.70, 89.95 }, Volume = 1.3, Group = "Voice" },
	VO_LAY_KHOA = { Asset = VOICE_ECHO, Region = { 99.44, 103.40 }, Volume = 1.3, Group = "Voice" },
	VO_LAY_LUC = { Asset = VOICE_ECHO, Region = { 90.47, 94.36 }, Volume = 1.3, Group = "Voice" },
	VO_LAY_MAI = { Asset = VOICE_ECHO, Region = { 103.92, 107.99 }, Volume = 1.3, Group = "Voice" },
	VO_LAY_TIN = { Asset = VOICE_ECHO, Region = { 94.88, 98.92 }, Volume = 1.3, Group = "Voice" },
	VO_LAY_TUNG = { Asset = VOICE_ECHO, Region = { 108.51, 112.50 }, Volume = 1.3, Group = "Voice" },
	-- Giấy tờ nhặt được
	ST_N1_FILE07 = { Asset = VOICE_ECHO, Region = { 117.54, 124.95 }, Volume = 1.5, Group = "Voice" },
	ST_N2_LETTER = { Asset = VOICE_ECHO, Region = { 140.32, 146.22 }, Volume = 1.5, Group = "Voice" },
	ST_N2_ROSTER = { Asset = VOICE_ECHO, Region = { 125.47, 139.80 }, Volume = 1.5, Group = "Voice" },
}

local Monsters: { [string]: MonsterAudio } = {
	Guard = {
		Loop = {
			Patrol = "Guard_Patrol",
			Suspicious = "Guard_Suspicious",
			Chase = "Guard_Chase",
			Leave = "Guard_Patrol",
		},
		Enter = {
			Chase = "Guard_Alert", -- phát hiện: âm bắt đầu (Loop.Chase lặp tiếp suốt lúc dí)
			Catch = "Guard_Catch", -- bắt được: âm cuối (Loop.Chase tự tắt vì Catch không có âm lặp)
		},
		ChaseStinger = "Stinger_Chase",
		CatchStinger = "Hu_GuardBat", -- (21/12) bị Guard bắt: tiếng hù
		LoopAfterTasks = { Chase = 1 }, -- (Thành 17/12) tiếng gừ lúc dí chỉ có từ khi xong 1 task (2 → 1, 28/12)
	},
	Intruder = {
		ChaseStinger = "Stinger_Chase", -- (Thành 02/12) bị Intruder dí cũng nghe cảnh báo, chung file với Guard
		CatchStinger = "Hu_IntruderBat", -- (21/12) bị Intruder bắt: tiếng hù
	},
}
-- Shade (trận boss, loại Shade_<nấc>): bị bắt thì nghe tiếng hù (góp ý 20/12: thiếu âm jumpscare)
for level = 0, 3 do
	Monsters[`Shade_{level}`] = { CatchStinger = "Hu_ThoHienMa" }
end

-- Âm đồ vật (Controllers/Presentation/WorldAudio): tên Model/Part trong map → id âm lặp 3D.
-- Ghi đè cho riêng một vật: Attribute AmThanh = "<id>" trên vật đó; AmThanh = "" để vật đó im.
local Objects: { [string]: string } = {
	QuatTran = "Vat_QuatTran",
	QuatTranDon = "Vat_QuatTran",
	DenOng = "Vat_DenOng",
	LoPizza = "Vat_LuaLo",
	HopCauChi = "Vat_DienRe",
	TiVi = "Vat_TiviNhieu",
	TV = "Vat_TiviNhieu",
}

-- Âm cửa theo Attribute Kieu của Model tag Door. Ghi đè: Attribute AmCua trên cánh hoặc Model cửa ("" = im).
local Doors: { [string]: string } = {
	Mo = "Mot_CuaKeo",
	Keo = "Mot_CuaSat",
}

-- Âm phát ngay khi bắt đầu giữ E (Controllers/Presentation/PlayerAudio), 3D tại vật, ai ở gần cũng nghe.
-- Thứ tự: Attribute AmBatDau trên node ("" = im)
--   → node có KeyId: vật không phải cửa thì LayChia; vật là cửa đang khoá cùng KeyId thì MoKhoa
--   → theo Nhom.
-- MinigameOpen: 2D cho chính mình khi server mở mini game.
local InteractStart: { MoKhoa: string, LayChia: string, MinigameOpen: string, ByNhom: { [string]: string } } = {
	MoKhoa = "Mot_MoKhoa",
	LayChia = "Mot_LayChia",
	MinigameOpen = "Mot_GiuE_Xong",
	ByNhom = {
		ThuChiaXe_44 = "Mot_RutChia",
	},
}

-- Âm khi mang vật của task (Controllers/Presentation/PlayerAudio), 3D tại người mang.
-- Key: Player.TaskCarry có "Chia:" (đang mang chìa của task) thì kêu theo nhịp bước chân.
local Carry: { Key: string } = {
	Key = "Mot_ChiaLengKeng_Buoc",
}

-- Đèn pin: theo Attribute FlashlightOn của từng người chơi; 3D tại đầu nhân vật.
-- Bật và tắt đang dùng chung một âm; muốn tách thì thêm id mới vào Sounds rồi đổi Off.
local Flashlight: { On: string, Off: string } = {
	On = "Mot_DenPin",
	Off = "Mot_DenPin",
}

-- Chỗ trốn theo Attribute Kind của Model tag HidingSpot (Locker | Bed | Toilet); 3D tại chỗ trốn.
-- Vào và ra đang dùng chung một âm. Loại nào không có trong bảng thì im.
-- Ghi đè riêng một chỗ: Attribute AmVao / AmRa trên Model ("" = im).
local Hiding: { Enter: { [string]: string }, Exit: { [string]: string } } = {
	Enter = {
		Locker = "Mot_TuTron",
	},
	Exit = {
		Locker = "Mot_TuTron",
	},
}

-- Âm nền 2D môi trường: Indoor khi camera trong khối tag Building, Outdoor khi ở ngoài, Always phát suốt
local Ambience: { [string]: { string } } = {
	Indoor = { "Nen_PhongTrong" },
	Outdoor = { "Nen_DemNgoaiTroi", "Nen_GioNhe" },
	Always = {},
}

-- Nhạc nền ambience theo bối cảnh (mỗi thời điểm chỉ phát tối đa 1 bài trong AmbienceMusic)
local Music = {
	Lobby = "Nhac_Lobby",
	BossShade = "Nhac_BossShade",
	ByNight = {
		[1] = {
			Main = {
				"Nhac_Dem1_BetweenPillars",
				"Nhac_Dem1_IntoTheVoid",
				"Nhac_Dem1_Corridors",
				"Nhac_Dem1_EerieAmbience",
			},
			NearMonster = {
				"Nhac_QuaiGan_IntoTheDark",
				"Nhac_QuaiGan_FeelingUneasy",
			},
		},
		[2] = {
			Main = {
				"Nhac_Dem2_MajesticPower",
				"Nhac_Dem2_DarkDrone12",
				"Nhac_Dem2_HollowRumble3",
			},
			NearMonster = {
				"Nhac_QuaiGan_CallsDarkness",
				"Nhac_QuaiGan_IntoTheDark",
				"Nhac_QuaiGan_FeelingUneasy",
			},
		},
	} :: { [number]: NightMusic },
}

-- Bước chân theo tên Enum.Material của sàn; vật liệu không có trong bảng thì dùng Default
local Footsteps: { [string]: string } = {
	Default = "Buoc_Gach",
	Grass = "Buoc_Co",
	LeafyGrass = "Buoc_Co",
	Ground = "Buoc_Co",
	Mud = "Buoc_Co",
	Sand = "Buoc_Co",
	Wood = "Buoc_Go",
	WoodPlanks = "Buoc_Go",
	Metal = "Buoc_Sat",
	DiamondPlate = "Buoc_Sat",
	CorrodedMetal = "Buoc_Sat",
	Foil = "Buoc_Sat",
}

-- Âm lượng mặc định của từng nhóm (0–1). Master nhân với mọi nhóm.


-- Chuỗi hiệu ứng cho giọng máy (StoryDefs.Voices.Effect): nối lần lượt từ giọng tới loa. Giọng thu sẵn thì đã xử lý
-- trong file, không dùng bảng này. Tail: số giây còn vang sau khi đọc xong
export type VoiceEffect = { Tail: number, Chain: { { Class: string, Set: { [string]: any } } } }
local VoiceEffects: { [string]: VoiceEffect } = {
	-- Băng cassette của chú Tư: mất tiếng trầm và tiếng cao, hơi rè
	Tape = { Tail = 0.6, Chain = {
		{ Class = "AudioFilter", Set = { FilterType = Enum.AudioFilterType.Highpass12dB, Frequency = 170 } },
		{ Class = "AudioFilter", Set = { FilterType = Enum.AudioFilterType.Lowpass12dB, Frequency = 4300 } },
		{ Class = "AudioDistortion", Set = { Level = 0.2 } },
		{ Class = "AudioReverb", Set = { DecayTime = 0.6, WetLevel = -15 } },
	} },
	-- Loa sân: tiếng mỏng, vỡ, dội lại từ các toà nhà
	Loudspeaker = { Tail = 2.5, Chain = {
		{ Class = "AudioFilter", Set = { FilterType = Enum.AudioFilterType.Highpass24dB, Frequency = 430 } },
		{ Class = "AudioFilter", Set = { FilterType = Enum.AudioFilterType.Lowpass24dB, Frequency = 3500 } },
		{ Class = "AudioDistortion", Set = { Level = 0.5 } },
		{ Class = "AudioEcho", Set = { DelayTime = 0.17, Feedback = 0.32, WetLevel = -7 } },
		{ Class = "AudioReverb", Set = { DecayTime = 2.2, WetLevel = -12 } },
	} },
	-- Bộ đàm
	Radio = { Tail = 0.3, Chain = {
		{ Class = "AudioFilter", Set = { FilterType = Enum.AudioFilterType.Highpass24dB, Frequency = 480 } },
		{ Class = "AudioFilter", Set = { FilterType = Enum.AudioFilterType.Lowpass24dB, Frequency = 2900 } },
		{ Class = "AudioDistortion", Set = { Level = 0.45 } },
	} },
	-- Tiếng vọng của đêm cũ: tối, vang dài
	Ghost = { Tail = 4, Chain = {
		{ Class = "AudioFilter", Set = { FilterType = Enum.AudioFilterType.Lowpass12dB, Frequency = 3000 } },
		{ Class = "AudioReverb", Set = { DecayTime = 4.5, WetLevel = -3, DryLevel = -3, HighCutFrequency = 4500 } },
	} },
}

-- Âm lượng mặc định của từng nhóm (0–1). Master nhân với mọi nhóm.
local GroupVolumes: { [string]: number } = {
	Master = 1,
	SFX = 1,
	Voice = 1, -- lời thoại
	Monster = 1,
	UI = 1,
	Ambience = 1,
	Music = 1,
}

return DeepFreeze({
	Sounds = Sounds,
	Monsters = Monsters,
	VoiceEffects = VoiceEffects,
	GroupVolumes = GroupVolumes,
	Objects = Objects,
	Doors = Doors,
	InteractStart = InteractStart,
	Flashlight = Flashlight,
	Carry = Carry,
	Hiding = Hiding,
	Ambience = Ambience,
	Music = Music,
	Footsteps = Footsteps,

})
