--!strict
-- Bảng âm thanh cho Controllers/Presentation/Audio. Bên Audio giao file thì chỉ cần điền Asset.
--   - Asset = "": chưa có file. Controller bỏ qua id đó và cảnh báo một lần, game vẫn chạy bình thường.
--   - Asset là danh sách: mỗi lần phát bốc ngẫu nhiên một file (tiếng bước, tiếng gõ cho đỡ lặp).
--   - File phải là asset mà experience này có quyền dùng; không thì Output báo "không tải được".
-- Thêm âm mới: thêm một dòng vào Sounds rồi gọi Audio.Play2D / PlayAt / Attach với id đó.
-- Thêm âm cho quái: điền vào Monsters theo mã quái (Attribute Kind) và AIState
-- (Patrol | Suspicious | Chase | Catch | Leave).
-- Lưu ý: Catch chỉ kéo dài trong một frame trên server (Catch → Leave ngay), client có thể không
-- thấy giá trị này nên đừng gắn âm vào Enter.Catch. Âm lúc bắt sẽ làm cùng KnockdownService.
local DeepFreeze = require(script.Parent.Parent.Util.DeepFreeze)

export type Sound = {
	Asset: string | { string }, -- "rbxassetid://…", hoặc danh sách để bốc ngẫu nhiên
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
}

local Sounds: { [string]: Sound } = {
	-- Guard
	Guard_Patrol = { Asset = "", Volume = 0.8, Looping = true, Group = "Monster", MinDistance = 5, MaxDistance = 60 },
	Guard_Suspicious = { Asset = "", Volume = 0.8, Looping = true, Group = "Monster", MinDistance = 5, MaxDistance = 60 },
	Guard_Chase = { Asset = "", Volume = 1, Looping = true, Group = "Monster", MinDistance = 5, MaxDistance = 80 },
	Guard_Alert = { Asset = "", Volume = 1, Group = "Monster", MinDistance = 5, MaxDistance = 80 }, -- vừa thấy người

	-- Người chơi
	Stinger_Chase = { Asset = "", Volume = 0.9, Group = "Music" }, -- 2D: mình vừa bị dí

	-- Giao diện
	UI_Click = { Asset = "", Volume = 0.6, Group = "UI" },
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
			Chase = "Guard_Alert",
		},
		ChaseStinger = "Stinger_Chase",
	},
}

-- Âm lượng mặc định của từng nhóm (0–1). Master nhân với mọi nhóm.
local GroupVolumes: { [string]: number } = {
	Master = 1,
	SFX = 1,
	Monster = 1,
	UI = 1,
	Ambience = 1,
	Music = 1,
}

return DeepFreeze({
	Sounds = Sounds,
	Monsters = Monsters,
	GroupVolumes = GroupVolumes,
})