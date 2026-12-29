--!strict
-- Câu chữ của cốt truyện Tiểu đội 9 và lúc phát (kịch bản Sang 23/12, Tiến 25/12). Client Presentation/Story và
-- Presentation/StoryScreen đọc bảng này; thời lượng, khoảng cách nằm ở Config.Story.
--   - En là chữ hiện trên màn hình (và là lời đọc), Vi là bản tiếng Việt. Tên lính viết không dấu như trên map.
--   - Voice là mã trong AudioDefs.Sounds (giọng thu bằng Qwen3-TTS, Tiến 30/12, nhiều câu chung một file). Seconds của
--     từng dòng khớp với nhịp đọc trong file: thu lại câu nào thì chỉnh Seconds câu đó. Câu để En = "" chỉ có tiếng.
--   - Đêm 1 không câu nào được nhắc điểm danh.
local DeepFreeze = require(script.Parent.Parent.Util.DeepFreeze)

-- Speaker của dòng thắng Speaker của cả câu; không có thì là phụ đề mô tả, vd "[Someone shouts in the distance]"
-- Say, SayAs: lời và người nói cho giọng máy khi khác phụ đề (câu chỉ có tiếng, câu mô tả)
export type Line = { En: string, Vi: string, Seconds: number, Speaker: string?, Say: string?, SayAs: string? }

-- Giọng máy của Roblox (AudioTextToSpeech), dự phòng khi câu chưa có file trong AudioDefs. VoiceId: danh sách giọng
-- trong tài liệu Roblox; Pitch: nửa cung; Speed: nhịp đọc; Effect: chuỗi hiệu ứng trong AudioDefs.VoiceEffects.
-- Người không có trong bảng Voices thì chỉ có chữ
export type Voice = { VoiceId: string, Pitch: number?, Speed: number?, Volume: number?, Effect: string? }

export type Cue = {
	Id: string, -- mỗi mã phát một lần mỗi đêm
	Voice: string?, -- mã âm trong AudioDefs.Sounds, một file cho cả câu
	Sound: string?, -- âm có sẵn phát kèm lúc mở câu (rè loa, lật giấy)
	Speaker: string?,
	Priority: number, -- lớn nói trước: 3 loa sự kiện, 2 chú Tư, 1 manh mối task, 0 tiếng vọng
	Echo: boolean?, -- tiếng vọng của đêm cũ: chữ nhạt, cách nhau, bỏ nếu chưa kịp phát khi điểm danh hay boss bắt đầu
	Urgent: boolean?, -- hiện ngay kể cả lúc đang bị rượt
	Lines: { Line },
}

-- Tiếng trong màn mở đầu. At là giây trong câu; có Every thì lặp tới giây To; có Seconds thì tắt sau bấy nhiêu giây
export type IntroSound = { Id: string, At: number, To: number?, Every: number?, Seconds: number? }

export type ClockCue = { Minute: number, Cue: Cue }
export type TaskCue = { Group: string, Step: number, Any: boolean?, Cue: Cue } -- Any: xong một vật của bước là phát

local TU = "UNCLE TU"
local LOUDSPEAKER = "LOUDSPEAKER"

local Voices: { [string]: Voice } = {
	[TU] = { VoiceId = "5", Pitch = -4, Speed = 0.9, Volume = 1.6, Effect = "Tape" },
	[LOUDSPEAKER] = { VoiceId = "4", Pitch = -1, Speed = 0.95, Volume = 1.6, Effect = "Loudspeaker" },
	["DUTY DESK"] = { VoiceId = "3", Volume = 1.5, Effect = "Radio" },
	BAO = { VoiceId = "1", Pitch = -4, Speed = 0.9, Volume = 1.6, Effect = "Ghost" },
	KHOA = { VoiceId = "7", Volume = 1.4, Effect = "Ghost" },
	MAI = { VoiceId = "6", Volume = 1.4, Effect = "Ghost" },
	TUNG = { VoiceId = "3", Pitch = -3, Speed = 0.95, Volume = 1.4, Effect = "Ghost" },
	AN = { VoiceId = "8", Pitch = 3, Speed = 0.9, Volume = 1.4, Effect = "Ghost" },
}

-- Bảy người của Tiểu đội 9, theo thứ tự gọi tên. An luôn đứng cuối
local Squad: { string } = { "Bao", "Luc", "Tin", "Khoa", "Mai", "Tung", "Le Hoai An" }

-- Mở đầu trên nền đen, trước Đêm 1. Tổng Seconds + 1 không được quá Config.Night.StartDelayByNight.
-- Mã SFX_ là âm đang chờ thu; các âm còn lại dùng tạm file có sẵn trong game
local Intro = {
	Skip = "Hold E to skip",
	SkipGamepad = "Hold X to skip",
	SkipTouch = "Hold here to skip",
	Lines = {
		{
			Voice = "VO_MO_01", Seconds = 6.2,
			En = "This place was once a trench.\nSquad 9, seven soldiers, kept the night watch.",
			Vi = "Nơi này từng là một chiến hào. Tiểu đội 9, bảy người, gác ca đêm.",
			Sounds = { { Id = "Buoc_Co", At = 0.6, To = 4.4, Every = 0.62 } },
		},
		{
			Voice = "VO_MO_02", Seconds = 4.7,
			En = "One night, the enemy dropped bombs.\nNo one survived.",
			Vi = "Một đêm, địch thả bom. Không ai sống sót.",
			Sounds = { { Id = "SFX_MAYBAY_GAN", At = 0, Seconds = 4 } },
		},
		{
			Voice = "VO_MO_03", Seconds = 4.6,
			En = "But they don't know they died.\nEvery night, they stand watch.",
			Vi = "Nhưng họ không biết mình đã chết. Đêm nào họ cũng ra gác.",
			Sounds = { { Id = "Buoc_Co", At = 1, To = 4.4, Every = 0.62 } },
		},
		{
			Voice = "VO_MO_04", Seconds = 4.2,
			En = "And every night, they hunt the enemy.",
			Vi = "Và đêm nào họ cũng đi tìm quân địch.",
			Sounds = { { Id = "Hu_BuocTheo", At = 0.3, To = 2.1, Every = 0.6 }, { Id = "Hu_ThoSauGay", At = 2.5, Seconds = 1.8 } },
		},
		{
			Voice = "VO_MO_05", Seconds = 5.3,
			En = "Your shift: midnight to 6 AM.\nDon't let them see you.",
			Vi = "Ca của bạn: 0h tới 6h. Đừng để họ thấy bạn.",
			Sounds = { { Id = "Mot_DenPin", At = 0.5 }, { Id = "Mot_KhoaCua", At = 1.6, Seconds = 1.6 } },
		},
	} :: { { Voice: string, Seconds: number, En: string, Vi: string, Sounds: { IntroSound } } },
}

local NightCard: { [number]: string } = {
	[1] = "NIGHT 1 · CLOCKING IN",
	[2] = "NIGHT 2 · ROLL CALL",
}

-- Băng cassette của chú Tư, ngay sau thẻ đầu đêm
local Opening: { [number]: Cue } = {
	[1] = {
		Id = "VO_TU_01", Voice = "VO_TU_01", Speaker = TU, Priority = 2,
		Lines = {
			{ En = "Gate's locked, so listen close.", Vi = "Cổng khoá rồi, nghe cho kỹ.", Seconds = 2.6 },
			{ En = "There are seven soldiers out there. Long dead, and they still think they're at war.", Vi = "Ngoài đó có bảy người lính, chết lâu rồi mà cứ tưởng còn đánh nhau.", Seconds = 5.4 },
			{ En = "Carry a light at night and you're the enemy.", Vi = "Ai cầm đèn đi đêm, họ coi là địch.", Seconds = 3.5 },
			{ En = "Hear three knocks, run.", Vi = "Nghe gõ ba tiếng thì chạy.", Seconds = 2.3 },
			{ En = "There's a girl who stands behind you, behind doors.", Vi = "Có con bé hay đứng sau lưng, sau cửa.", Seconds = 4.5 },
			{ En = "They don't rest till six.", Vi = "Sáu giờ họ mới nghỉ.", Seconds = 2.6 },
		},
	},
	[2] = {
		Id = "VO_TU_04", Voice = "VO_TU_04", Speaker = TU, Priority = 2,
		Lines = {
			{ En = "At three the speaker calls names.", Vi = "Ba giờ loa gọi tên,", Seconds = 2.9 },
			{ En = "Go stand in the yard by the canteen. Don't miss it.", Vi = "ra sân mà đứng, đừng vắng mặt.", Seconds = 4.1 },
			{ En = "That night, they were calling names when the bombs fell.", Vi = "Đêm đó đang gọi tên thì bom rơi.", Seconds = 4 },
		},
	},
}

-- Tiếng Tiểu đội 9 vọng lại đúng giờ của đêm cũ (phút game). Đêm 1 bị nghẹt nên phần lớn chỉ có tiếng
local Clock: { [number]: { ClockCue } } = {
	[1] = {
		{ Minute = 10, Cue = { Id = "VO_DA_01_N1", Voice = "VO_DA_01_N1", Priority = 0, Echo = true, Lines = { { En = "", Vi = "Tiểu đội 9, vào vị trí.", SayAs = "BAO", Say = "Squad 9, take your posts.", Seconds = 3.6 } } } },
		{ Minute = 65, Cue = { Id = "VO_DA_02_N1", Voice = "VO_DA_02_N1", Priority = 0, Echo = true, Lines = { { En = "[Someone shouts in the distance]", Vi = "Có đèn! Đằng kia có đèn!", SayAs = "KHOA", Say = "A light! There's a light over there!", Seconds = 3.5 } } } },
		{ Minute = 90, Cue = { Id = "VO_DA_03_N1", Voice = "VO_DA_03_N1", Priority = 0, Echo = true, Lines = { { En = "", Vi = "Mật khẩu? Không ai đáp. Vào.", SayAs = "TUNG", Say = "Password? No answer. Go in.", Seconds = 5 } } } },
		{ Minute = 125, Cue = { Id = "VO_DA_04_N1", Voice = "VO_DA_04_N1", Priority = 0, Echo = true, Lines = { { En = "[A girl's voice, crackling like a radio]", Vi = "Máy bay đang tới. Mình còn rút kịp.", SayAs = "AN", Say = "Planes are coming. We still have time to pull back.", Seconds = 4.5 } } } },
		{ Minute = 135, Cue = { Id = "VO_DA_05_N1", Voice = "VO_DA_05_N1", Priority = 0, Echo = true, Lines = { { En = "", Vi = "Không rút. Tắt hết đèn.", SayAs = "BAO", Say = "We stay. Kill every light.", Seconds = 3.6 } } } },
		{ Minute = 165, Cue = { Id = "VO_DA_06_N1", Voice = "VO_DA_06_N1", Priority = 0, Echo = true, Lines = { { En = "", Vi = "An, vào thùng này. Nghe gọi tên thì hẵng ra.", SayAs = "BAO", Say = "An, into this crate. Don't come out until you hear your name.", Seconds = 5.1 } } } },
	},
	[2] = {
		{ Minute = 10, Cue = { Id = "VO_DA_01", Voice = "VO_DA_01", Speaker = "BAO", Priority = 0, Echo = true, Lines = { { En = "Squad 9, take your posts.", Vi = "Tiểu đội 9, vào vị trí.", Seconds = 3.6 } } } },
		{ Minute = 65, Cue = { Id = "VO_DA_02", Voice = "VO_DA_02", Speaker = "KHOA", Priority = 0, Echo = true, Lines = { { En = "A light! There's a light over there!", Vi = "Có đèn! Đằng kia có đèn!", Seconds = 3.1 } } } },
		{ Minute = 90, Cue = { Id = "VO_DA_03", Voice = "VO_DA_03", Priority = 0, Echo = true, Lines = {
			{ Speaker = "MAI", En = "Password?", Vi = "Mật khẩu?", Say = "Pass word?", Seconds = 1.8 },
			{ Speaker = "TUNG", En = "No answer. Go in.", Vi = "Không ai đáp. Vào.", Seconds = 2.8 },
		} } },
		{ Minute = 125, Cue = { Id = "VO_DA_04", Voice = "VO_DA_04", Speaker = "AN", Priority = 0, Echo = true, Lines = { { En = "Planes are coming. We still have time to pull back.", Vi = "Máy bay đang tới. Mình còn rút kịp.", Seconds = 4.5 } } } },
		{ Minute = 135, Cue = { Id = "VO_DA_05", Voice = "VO_DA_05", Speaker = "BAO", Priority = 0, Echo = true, Lines = { { En = "We stay. Kill every light.", Vi = "Không rút. Tắt hết đèn.", Seconds = 3.6 } } } },
		{ Minute = 150, Cue = { Id = "VO_LOA_01", Voice = "VO_LOA_01", Sound = "Mot_LoaThongBao", Speaker = LOUDSPEAKER, Priority = 3, Lines = { { En = "Roll call in thirty minutes, in the yard by the canteen.", Vi = "Ba mươi phút nữa điểm danh ở sân căng tin.", Seconds = 5 } } } },
		{ Minute = 165, Cue = { Id = "VO_DA_06", Voice = "VO_DA_06", Speaker = "BAO", Priority = 0, Echo = true, Lines = { { En = "An, into this crate. Don't come out until you hear your name.", Vi = "An, vào thùng này. Nghe gọi tên thì hẵng ra.", Seconds = 5.1 } } } },
		{ Minute = 250, Cue = { Id = "VO_DA_07", Voice = "VO_DA_07", Speaker = "AN", Priority = 0, Echo = true, Lines = { { En = "Have they called the names yet? Can I come out now?", Vi = "Gọi tên xong chưa? Tôi ra được chưa?", Seconds = 4.5 } } } },
	},
}

-- Manh mối khi xong một bước task (Nhom, Step trên TaskNode). Chỉ người ở gần thấy; vật thật đã đặt sẵn trên map
local TaskSteps: { [number]: { TaskCue } } = {
	[1] = {
		{ Group = "DonLop_02", Step = 2, Any = true, Cue = { Id = "ST_N1_BOARD02", Priority = 1, Lines = {
			{ En = "[Old chalk shows through: KEEP THE LIGHTS OFF]", Vi = "ĐỪNG BẬT ĐÈN", Seconds = 4 },
		} } },
		{ Group = "CatHoSo_07", Step = 2, Cue = { Id = "ST_N1_FILE07", Voice = "ST_N1_FILE07", Sound = "Mot_LatGiay", Speaker = "SQUAD 9 FILE", Priority = 1, Lines = {
			{ En = "A light gave the trench away.", Vi = "Chiến hào bị lộ vì có ánh đèn.", Seconds = 2.1 },
			{ En = "Squad 9 had nearly an hour's warning. They did not pull back.", Vi = "Tiểu đội 9 đã được báo trước gần một giờ. Không rút.", Seconds = 5 },
		} } },
	},
	[2] = {
		{ Group = "DoRadio_21", Step = 2, Cue = { Id = "VO_LOA_06", Voice = "VO_LOA_06", Priority = 1, Lines = {
			{ Speaker = "DUTY DESK", En = "Duty desk calling Squad 9... uniforms not yet collected.", Vi = "Trực ban gọi Tiểu đội 9… quân trang chưa thu hồi.", Seconds = 4.5 },
			{ Speaker = "AN", En = "Planes coming... lights off... turn off every light...", Vi = "Máy bay tới… tắt đèn đi… tắt hết đèn đi…", Seconds = 5.5 },
		} } },
		{ Group = "KiemKe_27", Step = 2, Cue = { Id = "ST_N2_UNIFORM", Priority = 1, Lines = {
			{ En = "[Seven uniforms, caked in mud. Dug up when they built this place.]", Vi = "Bảy bộ. Đào được khi xây khu huấn luyện.", Seconds = 4.5 },
		} } },
		{ Group = "SoatHoSo_30", Step = 4, Cue = { Id = "ST_N2_ROSTER", Voice = "ST_N2_ROSTER", Sound = "Mot_LatGiay", Speaker = "DUTY ROSTER", Priority = 1, Lines = {
			{ En = "Luc, Tin, Khoa: patrol the trench.", Vi = "Lực, Tín, Khoa: tuần hào.", Seconds = 3.5 },
			{ En = "Mai, Tung: check the dugouts. Knock three times, no answer means enemy.", Vi = "Mai, Tùng: soát hầm, gõ ba tiếng, không đáp là địch.", Seconds = 6.2 },
			{ En = "Bao: command. An: radio.", Vi = "Bảo: chỉ huy. An: trực máy.", Seconds = 3.5 },
		} } },
		{ Group = "DonPhong_25", Step = 2, Cue = { Id = "ST_N2_LETTER", Voice = "ST_N2_LETTER", Sound = "Mot_LatGiay", Speaker = "UNSENT LETTER", Priority = 1, Lines = {
			{ En = "If they fall, let them fall here. Our people are asleep behind us. - Bao", Vi = "Nếu có rơi thì rơi xuống đây. Phía sau anh em còn đang ngủ. – Bảo", Seconds = 6 },
		} } },
	},
}

-- Đêm 2 · lúc loa báo tập hợp ở 33 để vào kho 27 (NightState.Assemble)
local Assemble: Cue = {
	Id = "VO_TU_05", Voice = "VO_TU_05", Speaker = TU, Priority = 2, Urgent = true,
	Lines = {
		{ En = "Warehouse 27 stands right where the bombs hit.", Vi = "Kho 27 xây ngay chỗ bom rơi.", Seconds = 4.1 },
		{ En = "Little An is still hiding in there.", Vi = "Con bé An còn trốn trong đó.", Seconds = 2.9 },
		{ En = "If a shelf shakes, turn away. Don't look.", Vi = "Kệ nào rung thì quay mặt đi, đừng nhìn.", Seconds = 4 },
	},
}

-- Trận boss
local Boss = {
	Start = {
		Id = "VO_BAO_01", Voice = "VO_BAO_01", Speaker = "BAO", Priority = 3, Urgent = true,
		Lines = { { En = "Put my squad's things down.", Vi = "Bỏ đồ của anh em tôi xuống.", Seconds = 3.2 } },
	} :: Cue,
	-- Báo trước lần cắt đèn đầu tiên
	Planes = {
		Id = "VO_LOA_04", Voice = "VO_LOA_04", Sound = "Mot_LoaThongBao", Speaker = LOUDSPEAKER, Priority = 3, Urgent = true,
		Lines = { { En = "Planes! Lights out soon!", Vi = "Máy bay! Sắp tắt đèn!", Seconds = 3 } },
	} :: Cue,
	LightsOut = {
		Id = "VO_LOA_05", Voice = "VO_LOA_05", Speaker = LOUDSPEAKER, Priority = 3, Urgent = true,
		Lines = { { En = "Lights out!", Vi = "Tắt đèn!", Seconds = 2 } },
	} :: Cue,
	-- Nhận một bộ quân trang; {name} là người lính của bộ đó, và chính người đó thì thầm câu sau
	Take = "{name}'s uniform. This shift is yours now.",
	TakeVoice = {
		Bao = "VO_LAY_BAO", Luc = "VO_LAY_LUC", Tin = "VO_LAY_TIN", Khoa = "VO_LAY_KHOA", Mai = "VO_LAY_MAI",
		Tung = "VO_LAY_TUNG", ["Le Hoai An"] = "VO_LAY_AN",
	} :: { [string]: string },
}

-- Điểm danh Đêm 2: sau khi đủ người, loa gọi thêm một cái tên
local RollCall = {
	Voice = "VO_LOA_03",
	Sound = "Mot_LoaThongBao",
	Name = "LE HOAI AN",
	Say = "Hoai An.", -- giọng loa; Roblox từ chối đọc "Le Hoai An"
	SayAs = LOUDSPEAKER,
	NoAnswer = "NO ANSWER",
}

-- Câu hiện sau khi bị bắt, theo đêm rồi theo loại quái (Shade_<nấc> tính là Shade)
local Caught: { [number]: { [string]: string } } = {
	[1] = {
		Guard = "It saw your light.",
		Intruder = "You didn't give the password.",
		Shade = "Don't look at it.",
	},
	[2] = {
		Guard = "He thought you were signalling the planes.",
		Intruder = "They're still searching for the enemy from that night.",
		Shade = "He stayed so others could sleep.",
		An = "She thought you were the enemy.", -- trận boss: kệ rung, An lao ra
	},
}

-- Trên màn tổng kết
local NightEnd = {
	AllBack = { Speaker = TU, Voice = "VO_TU_02", En = "All of you still here? The last crew wasn't so lucky.", Vi = "Còn đủ người hả? Đội trước không được vậy đâu." },
	SomeLost = { Speaker = TU, Voice = "VO_TU_03", En = "Lost someone, huh... I did warn you.", Vi = "Thiếu người rồi hả… Chú dặn rồi mà." },
	Question = { [1] = { Voice = "VO_TU_09", En = "They had almost an hour to run. Why did no one run?", Vi = "Họ có gần một giờ để chạy. Vì sao không ai chạy?" } } :: { [number]: { Voice: string, En: string, Vi: string } },
	Lost = { Voice = "VO_TU_10", En = "Dawn never came. The night begins again.", Vi = "Trời chưa sáng. Đêm bắt đầu lại." },
}

-- Kết khi thắng boss: chú Tư gọi đủ bảy tên, ai đáp thì tên sáng lên
local Ending = {
	SayAs = TU, -- giọng máy gọi bảy tên và đọc các câu kết
	Dismiss = { Voice = "VO_TU_07", En = "Squad 9, all seven present.\nThe war is over. At ease.", Vi = "Tiểu đội 9, đủ bảy. Chiến tranh hết rồi. Nghỉ." },
	Log = { Voice = "VO_TU_08", En = "That night I was asleep in the rear dugout.\nIn the morning, every one of us woke up.", Vi = "Đêm đó chú ngủ ở hầm phía sau. Sáng dậy, cả đơn vị còn nguyên." },
	Card = "SHIFT OVER",
	CallSay = { "Bao.", "Luc.", "Tin.", "Khoa.", "Mai.", "Tung.", "Hoai An." }, -- lời cho giọng máy, theo thứ tự Squad
	CrateSound = "Mot_DatThung", -- nắp thùng An trốn mở ra, ngay trước khi An đáp
	CallVoice = { "VO_TU_06_BAO", "VO_TU_06_LUC", "VO_TU_06_TIN", "VO_TU_06_KHOA", "VO_TU_06_MAI", "VO_TU_06_TUNG", "VO_TU_06_AN" },
	AnswerVoice = { "VO_CO_BAO", "VO_CO_LUC", "VO_CO_TIN", "VO_CO_KHOA", "VO_CO_MAI", "VO_CO_TUNG", "VO_CO_AN" },
}

return DeepFreeze({
	Voices = Voices,
	Squad = Squad,
	Intro = Intro,
	NightCard = NightCard,
	Opening = Opening,
	Clock = Clock,
	TaskSteps = TaskSteps,
	Assemble = Assemble,
	Boss = Boss,
	RollCall = RollCall,
	Caught = Caught,
	NightEnd = NightEnd,
	Ending = Ending,
})
