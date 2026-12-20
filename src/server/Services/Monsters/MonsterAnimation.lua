--!strict
-- Services/Monsters/MonsterAnimation (cụm K5 Quái vật)
-- Chạy animation cho mọi quái của MonsterAI theo trạng thái và tốc độ thật. Animation lấy từ model quái:
-- Folder "Animations" chứa các Animation đặt đúng tên dưới đây (thiếu cái nào thì bỏ qua cái đó):
--   Scare     bắt được người (AIState = "Catch"): phát 1 lần rồi giữ khung cuối tới hết cảnh bị bắt
--   BreakDoor đang phá cửa (attribute Breaching do MonsterAI ghi): lặp tới khi cửa mở
--   Chase     đang dí (AIState = "Chase") và đang chạy; thiếu thì dùng Run, rồi Walk
--   Run       chạy nhanh khi không dí (hiếm); thiếu thì dùng Walk
--   Walk      đi tuần, đi kiểm tra tiếng động, rời đi sau khi bắt
--   Idle      đứng yên (nhìn quanh, chờ); thiếu thì quái đứng tư thế gốc
-- Attribute BaseSpeed (stud/giây) trên Walk/Run/Chase là tốc độ mà clip được làm, để chỉnh tốc độ phát cho
-- chân không trượt (mặc định Walk = PatrolSpeed, Run và Chase = ChaseSpeed). BaseSpeed càng nhỏ, bước càng nhanh.
-- Animation phải được upload dưới chủ sở hữu game (group SE370_4), nếu không sẽ không chạy.
-- Attribute DoiGocCuoi (Vector3, stud, hệ toạ độ HumanoidRootPart: -Z là phía trước) trên Scare: clip có dời thân
-- (Shade_Hu lao ~8,7 stud). Hết cảnh bắt thì dời HumanoidRootPart đúng đoạn đó và tắt clip ngay, thân đứng y
-- chỗ cuối cú lao thay vì giật ngược về chỗ cũ (Nam 20/12)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

-- Tên thư mục animation trong model quái. "Animation" là tên đang dùng trên Intruder
local FOLDERS = { "Animations", "Animation" }
local FADE = 0.2                    -- giây chuyển giữa 2 animation
local IDLE_BELOW = 1                -- stud/giây: chậm hơn thì coi như đứng yên
local MIN_RATE, MAX_RATE = 0.5, 1.6 -- giới hạn tốc độ phát của Walk/Run/Chase
local HOLD_BEFORE_END = 0.1         -- giây: clip không lặp dừng ở đây để giữ khung cuối
-- giây: tắt dần clip Scare khi hết cảnh bắt. Clip Scare của Shade dời hông ~2 stud, tắt nhanh thì thân bật ngược
-- về chỗ cũ (góp ý 20/12: "model bị giật ra sau khi hù")
local SCARE_FADE_OUT = 0.8

-- Tên clip → lặp hay không, độ ưu tiên
local CLIPS: { [string]: { looped: boolean, priority: Enum.AnimationPriority } } = {
	Idle = { looped = true, priority = Enum.AnimationPriority.Idle },
	Walk = { looped = true, priority = Enum.AnimationPriority.Movement },
	Run = { looped = true, priority = Enum.AnimationPriority.Movement },
	Chase = { looped = true, priority = Enum.AnimationPriority.Movement },
	BreakDoor = { looped = true, priority = Enum.AnimationPriority.Action },
	KnockDoor = { looped = true, priority = Enum.AnimationPriority.Action },
	Shock = { looped = true, priority = Enum.AnimationPriority.Action },
	Jump = { looped = false, priority = Enum.AnimationPriority.Action },
	Scare = { looped = false, priority = Enum.AnimationPriority.Action },
}
-- Tên khác được nhận cho cùng một clip
local ALIASES: { [string]: { string } } = {
	Scare = { "JumpScare" },
}
-- Clip đi lại: tốc độ phát theo tốc độ thật
local MOVING = { Walk = true, Run = true, Chase = true }

local function findFolder(model: Model): Instance?
	for _, name in FOLDERS do
		local folder = model:FindFirstChild(name)
		if folder then
			return folder
		end
	end
	return nil
end

local function findClip(folder: Instance, name: string): Animation?
	local found = folder:FindFirstChild(name)
	local aliases = ALIASES[name]
	if found == nil and aliases then
		for _, alt in aliases do
			found = folder:FindFirstChild(alt)
			if found then
				break
			end
		end
	end
	return if found and found:IsA("Animation") then found else nil
end

local MonsterAnimation = {}

type Rig = {
	tracks: { [string]: AnimationTrack },
	baseSpeed: { [string]: number },
	current: string?,
	scareShift: Vector3?,
}

local services: { [string]: any } = {}
local rigs: { [Model]: Rig } = {}       -- quái đã nạp được animation
local tried: { [Model]: boolean } = {}  -- đã thử nạp (kể cả không có animation), khỏi tìm lại

local function load(model: Model): Rig?
	local folder = findFolder(model)
	-- Rig nhập từ FBX có AnimationController riêng (bone nằm trong rig đó, chạy theo Scale của rig);
	-- không có thì dùng Humanoid
	local controller: Instance? = model:FindFirstChildWhichIsA("AnimationController", true)
		or model:FindFirstChildOfClass("Humanoid")
	if folder == nil or controller == nil then
		return nil
	end
	local animator = controller:FindFirstChildOfClass("Animator")
	if animator == nil then
		animator = Instance.new("Animator")
		if animator ~= nil then
			animator.Parent = controller
		end
	end
	local m = Config.Monster
	local rig: Rig = { tracks = {}, baseSpeed = {}, current = nil }
	for name, clip in CLIPS do
		local animation = findClip(folder :: Instance, name)
		if animation and animation.AnimationId ~= "" then
			local ok, track = pcall(function()
				return (animator :: Animator):LoadAnimation(animation)
			end)
			if ok and track then
				track.Looped = clip.looped
				track.Priority = clip.priority
				rig.tracks[name] = track
				local base = animation:GetAttribute("BaseSpeed")
				rig.baseSpeed[name] = if typeof(base) == "number" and base > 0
					then base
					elseif name == "Walk" then m.PatrolSpeed
					else m.ChaseSpeed
				local shift = animation:GetAttribute("DoiGocCuoi")
				if name == "Scare" and typeof(shift) == "Vector3" then
					rig.scareShift = shift
				end
			else
				warn(`[MonsterAnimation] {model.Name}: không nạp được {name} ({animation.AnimationId})`)
			end
		end
	end
	if next(rig.tracks) == nil then
		return nil
	end
	return rig
end

-- Chọn clip theo thứ tự ưu tiên: bắt người → phá cửa → đứng yên → dí → chạy nhanh → đi
local function pick(rig: Rig, model: Model, speed: number): string?
	local t = rig.tracks
	local state = model:GetAttribute("AIState")
	if state == "Catch" and t.Scare then
		return "Scare"
	end
	if model:GetAttribute("Stunned") == true and t.Shock then
		return "Shock"
	end
	if model:GetAttribute("Vaulting") == true and t.Jump then
		return "Jump"
	end
	if model:GetAttribute("Breaching") == true and t.BreakDoor then
		return "BreakDoor"
	end
	if model:GetAttribute("Knocking") == true and t.KnockDoor then
		return "KnockDoor"
	end
	if speed < IDLE_BELOW then
		return if t.Idle then "Idle" else nil
	end
	local m = Config.Monster
	local fast = speed > (m.PatrolSpeed + m.ChaseSpeed) / 2
	if state == "Chase" and t.Chase then
		return "Chase"
	end
	if (fast or state == "Chase") and t.Run then
		return "Run"
	end
	if t.Walk then
		return "Walk"
	end
	return if t.Chase then "Chase" elseif t.Run then "Run" else nil
end

-- Dời HumanoidRootPart theo đoạn thân đã lao trong clip (chỉ ngang), không xuyên tường
local function applyShift(model: Model, shift: Vector3)
	local root = model:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return
	end
	local move = root.CFrame:VectorToWorldSpace(Vector3.new(shift.X, 0, shift.Z))
	move = Vector3.new(move.X, 0, move.Z)
	local length = move.Magnitude
	if length < 0.05 then
		return
	end
	local ignore: { Instance } = { model }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local hit = workspace:Raycast(root.Position, move, params)
	if hit then
		length = math.max(0, (hit.Position - root.Position).Magnitude - 1)
	end
	root.CFrame = root.CFrame + move.Unit * length
end

local function update()
	for _, model in services.MonsterAI.All() do
		if model.Parent ~= workspace then
			continue -- đang bị cất (Suppressed lúc điểm danh)
		end
		if not tried[model] then
			tried[model] = true
			local loaded = load(model)
			if loaded then
				rigs[model] = loaded
			end
			model.Destroying:Connect(function()
				rigs[model] = nil
				tried[model] = nil
			end)
		end
		local rig = rigs[model]
		if rig == nil then
			continue
		end
		local root = model:FindFirstChild("HumanoidRootPart")
		if root == nil or not root:IsA("BasePart") then
			continue
		end
		local v = root.AssemblyLinearVelocity
		local speed = Vector3.new(v.X, 0, v.Z).Magnitude
		local name = pick(rig, model, speed)
		local current = rig.current
		-- Đổi clip khi cần. Clip lặp bị dừng (quái vừa được đưa ra lại sau Suppressed) thì phát lại;
		-- clip không lặp (Scare) chỉ phát 1 lần mỗi lần vào trạng thái.
		local restart = name ~= nil and name == current and CLIPS[name].looped and not rig.tracks[name].IsPlaying
		if name ~= current or restart then
			if current and current ~= name then
				if current == "Scare" and rig.scareShift then
					rig.tracks[current]:Stop(0)
					applyShift(model, rig.scareShift)
				else
					rig.tracks[current]:Stop(if current == "Scare" then SCARE_FADE_OUT else FADE)
				end
			end
			if name then
				rig.tracks[name]:Play(FADE, 1, 1) -- tốc độ 1: xóa AdjustSpeed(0) của lần giữ khung trước
			end
			rig.current = name
		end
		if name == nil then
			continue
		end
		local track = rig.tracks[name]
		if MOVING[name] then
			-- Tốc độ phát theo tốc độ thật để chân không trượt (quái tăng tốc dần nên clip cũng nhanh dần)
			track:AdjustSpeed(math.clamp(speed / rig.baseSpeed[name], MIN_RATE, MAX_RATE))
		elseif not CLIPS[name].looped and track.IsPlaying and track.Length > 0
			and track.TimePosition >= track.Length - HOLD_BEFORE_END then
			track:AdjustSpeed(0) -- giữ khung cuối tới khi đổi trạng thái
		end
	end
end

-- Độ dài clip (giây) của một quái, để hành vi riêng (IntruderAI) canh giờ gõ cửa, trèo cửa sổ.
-- nil nếu quái không có clip đó hoặc clip chưa nạp xong (khi đó bên gọi dùng số trong Config).
function MonsterAnimation.Length(model: Model, name: string): number?
	local rig = rigs[model]
	local track = if rig then rig.tracks[name] else nil
	if track and track.Length > 0 then
		return track.Length
	end
	return nil
end

function MonsterAnimation.Init(s: { [string]: any })
	services = s
end

function MonsterAnimation.Start()
	RunService.Heartbeat:Connect(update)
end

return MonsterAnimation
