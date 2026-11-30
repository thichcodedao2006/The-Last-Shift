--!strict
-- Controllers/Player/PlayerAnimation (bản 2, đề xuất 30/11)
-- Phát animation cho nhân vật của chính mình. Rig FBX có AnimationController giống quái; Animator phải có sẵn
-- trong AnimationController của model (tạo trên server) thì người khác mới thấy.
-- Clip lấy từ folder "Animations" trong character; không có thì ReplicatedStorage/Shared/Animations/NguoiChoi.
--   Di chuyển (lặp): Dung, Di, Chay, DiCham (nhận cả Idle, Walk, Run, SlowWalk)
--   Nằm:             Guc  State thành Downed (quái thả xuống): phát 1 lần, giữ khung cuối
--                    Bo   nằm mà di chuyển (lặp, theo tốc độ bò; đứng yên thì dừng hình)
--   Người cứu:       BatDauCuu (1 lần) → Cuu (lặp) trong lúc giữ E → CuuXong (1 lần) khi cứu xong
--   Người được cứu:  DuocCuu (lặp) khi có người giữ E cứu mình → DuocCuuXong (1 lần) khi đứng dậy
-- Khoá điều khiển khi: đang ngã (Guc), đang cứu, đang được cứu, đang phát CuuXong / DuocCuuXong.
-- Cứu bị ngắt (thả E, bị bắt, người nằm chết…) thì dừng animation và trả điều khiển ngay.
-- Attribute BaseSpeed (stud/giây) trên clip đi lại: tốc độ clip được làm, để chân không trượt.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local FADE = 0.2                    -- giây chuyển giữa 2 animation
local IDLE_BELOW = 0.5              -- stud/giây: chậm hơn thì coi như đứng yên
local MIN_RATE, MAX_RATE = 0.5, 1.6 -- giới hạn tốc độ phát clip đi lại
local HOLD_BEFORE_END = 0.1         -- giây: clip giữ khung cuối dừng ở đây
local DONE_GRACE = 0.15             -- giây: InteractId xoá sát InteractEnd vẫn tính là cứu xong
local REVIVE_TAG = "Revivable"      -- KnockdownService gắn lên character người đang nằm

type Clip = { looped: boolean, priority: Enum.AnimationPriority, aliases: { string }? }
local CLIPS: { [string]: Clip } = {
	Dung = { looped = true, priority = Enum.AnimationPriority.Idle, aliases = { "Idle" } },
	Di = { looped = true, priority = Enum.AnimationPriority.Movement, aliases = { "Walk" } },
	Chay = { looped = true, priority = Enum.AnimationPriority.Movement, aliases = { "Run" } },
	DiCham = { looped = true, priority = Enum.AnimationPriority.Movement, aliases = { "SlowWalk" } },
	Bo = { looped = true, priority = Enum.AnimationPriority.Action, aliases = { "Crawl" } },
	Cuu = { looped = true, priority = Enum.AnimationPriority.Action },
	DuocCuu = { looped = true, priority = Enum.AnimationPriority.Action },
	Guc = { looped = false, priority = Enum.AnimationPriority.Action2, aliases = { "Downed" } },
	BatDauCuu = { looped = false, priority = Enum.AnimationPriority.Action2 },
	CuuXong = { looped = false, priority = Enum.AnimationPriority.Action2 },
	DuocCuuXong = { looped = false, priority = Enum.AnimationPriority.Action2 },
}
local MOVING = { Di = true, Chay = true, DiCham = true, Bo = true }
local HOLD_END = { Guc = true } -- clip 1 lần giữ khung cuối thay vì tắt
local LOCK_ONESHOT = { Guc = true, BatDauCuu = true, CuuXong = true, DuocCuuXong = true }

type OneShot = { name: string, track: AnimationTrack, holding: boolean }

local PlayerAnimation = {}

local player = Players.LocalPlayer
local tracks: { [string]: AnimationTrack } = {}
local baseSpeed: { [string]: number } = {}
local loop: string? = nil      -- clip lặp đang phát
local oneShot: OneShot? = nil  -- clip 1 lần đang phát (đè lên clip lặp)
local character: Model? = nil
local humanoid: Humanoid? = nil
local root: BasePart? = nil
local lastState: any = nil
local wasReviving = false
local reviveEnd = 0
local locked = false

local function defaultSpeed(name: string): number
	local s = Config.Stamina
	if name == "Chay" then
		return s.RunSpeed
	elseif name == "DiCham" then
		return s.CrouchSpeed
	elseif name == "Bo" then
		return s.CrawlSpeed
	end
	return s.WalkSpeed
end

-- Bật/tắt điều khiển của PlayerModule mặc định (cùng cách CatchCamera)
local function setControls(enabled: boolean)
	local scripts = player:FindFirstChild("PlayerScripts")
	local playerModule = scripts and scripts:FindFirstChild("PlayerModule")
	if playerModule == nil then
		return
	end
	local ok, controls = pcall(function()
		return (require(playerModule :: any) :: any):GetControls()
	end)
	if ok and controls then
		if enabled then
			controls:Enable()
		else
			controls:Disable()
		end
	end
end

local function setLocked(want: boolean)
	if want == locked then
		return
	end
	locked = want
	setControls(not want)
	if want and humanoid then
		humanoid:Move(Vector3.zero)
	end
end

local function folderOf(model: Model): Instance?
	local own = model:FindFirstChild("Animations")
	if own then
		return own
	end
	local shared = ReplicatedStorage.Shared:FindFirstChild("Animations")
	return if shared then shared:FindFirstChild("NguoiChoi") else nil
end

local function findClip(folder: Instance, name: string, clip: Clip): Animation?
	local found = folder:FindFirstChild(name)
	if found == nil and clip.aliases then
		for _, alt in clip.aliases do
			found = folder:FindFirstChild(alt)
			if found then
				break
			end
		end
	end
	return if found and found:IsA("Animation") and found.AnimationId ~= "" then found else nil
end

-- Ưu tiên Animator trong AnimationController của rig (giống MonsterAnimation), không có thì của Humanoid
local function animatorOf(model: Model, hum: Humanoid): Animator?
	local deadline = os.clock() + 5
	repeat
		local controller = model:FindFirstChildWhichIsA("AnimationController", true)
		local found = (controller or hum):FindFirstChildOfClass("Animator")
		if found then
			return found
		end
		task.wait(0.1)
	until os.clock() > deadline
	return nil
end

local function clear()
	for _, track in tracks do
		track:Stop(0)
	end
	table.clear(tracks)
	table.clear(baseSpeed)
	loop, oneShot = nil, nil
	character, humanoid, root = nil, nil, nil
	wasReviving = false
	setLocked(false)
end

local function load(model: Model)
	clear()
	local hum = model:WaitForChild("Humanoid", 10)
	local r = model:WaitForChild("HumanoidRootPart", 10)
	if hum == nil or not hum:IsA("Humanoid") or r == nil or not r:IsA("BasePart") then
		return
	end
	local folder = folderOf(model)
	local animator = animatorOf(model, hum)
	if folder == nil or animator == nil then
		warn(`[PlayerAnimation] {model.Name}: thiếu folder Animations hoặc Animator`)
		return
	end
	for name, clip in CLIPS do
		local animation = findClip(folder, name, clip)
		if animation then
			local ok, track = pcall(function()
				return (animator :: Animator):LoadAnimation(animation)
			end)
			if ok and track then
				track.Looped = clip.looped
				track.Priority = clip.priority
				tracks[name] = track
				local base = animation:GetAttribute("BaseSpeed")
				baseSpeed[name] = if typeof(base) == "number" and base > 0 then base else defaultSpeed(name)
			else
				warn(`[PlayerAnimation] không nạp được {name} ({animation.AnimationId})`)
			end
		end
	end
	character, humanoid, root = model, hum, r
	lastState = player:GetAttribute("State")
end

local function stopOneShot()
	local shot = oneShot
	if shot then
		shot.track:Stop(FADE)
		oneShot = nil
	end
end

local function playOneShot(name: string)
	stopOneShot()
	local track = tracks[name]
	if track then
		track:Play(FADE)
		oneShot = { name = name, track = track, holding = false }
	end
end

local function setLoop(name: string?)
	if name == loop then
		return
	end
	local old = loop
	if old and tracks[old] then
		tracks[old]:Stop(FADE)
	end
	if name and tracks[name] then
		tracks[name]:Play(FADE)
	end
	loop = name
end

-- Mình đang giữ E vào một người đang nằm
local function revivingNow(): boolean
	local id = player:GetAttribute("InteractId")
	if typeof(id) ~= "string" or id == "" then
		return false
	end
	for _, target in CollectionService:GetTagged(REVIVE_TAG) do
		if target:GetAttribute("InteractId") == id then
			return true
		end
	end
	return false
end

-- Có người khác đang giữ E vào mình
local function beingRevivedNow(): boolean
	local id = if character then character:GetAttribute("InteractId") else nil
	if typeof(id) ~= "string" or id == "" then
		return false
	end
	for _, other in Players:GetPlayers() do
		if other ~= player and other:GetAttribute("InteractId") == id then
			return true
		end
	end
	return false
end

local function updateOneShot()
	local shot = oneShot
	if shot == nil then
		return
	end
	local track = shot.track
	if HOLD_END[shot.name] then
		if not shot.holding and track.Length > 0 then
			if not track.IsPlaying then
				track:Play(0) -- lỡ chạy hết trước khi kịp dừng: phát lại ở khung cuối
				track.TimePosition = track.Length - HOLD_BEFORE_END
			end
			if track.TimePosition >= track.Length - HOLD_BEFORE_END then
				track:AdjustSpeed(0)
				shot.holding = true
			end
		end
	elseif not track.IsPlaying then
		oneShot = nil
	end
end

local function step()
	local r = root
	if r == nil or r.Parent == nil then
		return
	end
	local v = r.AssemblyLinearVelocity
	local speed = Vector3.new(v.X, 0, v.Z).Magnitude
	local state = player:GetAttribute("State")

	-- Đổi State: gục, đứng dậy, chết
	if state ~= lastState then
		if state == "Downed" then
			playOneShot("Guc")
		elseif lastState == "Downed" and state == "Alive" then
			playOneShot("DuocCuuXong")
		elseif state == "Dead" then
			stopOneShot()
		end
		lastState = state
	end

	-- Người cứu: bắt đầu → BatDauCuu; hết giữ E đúng giờ → CuuXong; bị ngắt → dừng ngay
	local reviving = state == "Alive" and revivingNow()
	if reviving and not wasReviving then
		local finish = player:GetAttribute("InteractEnd")
		reviveEnd = if typeof(finish) == "number" then finish else 0
		playOneShot("BatDauCuu")
	elseif wasReviving and not reviving then
		if state == "Alive" and workspace:GetServerTimeNow() >= reviveEnd - DONE_GRACE then
			playOneShot("CuuXong")
		else
			stopOneShot()
		end
	end
	wasReviving = reviving

	-- Người nằm: có người cứu thì bỏ dáng Guc; đã nằm yên mà bò thì bỏ Guc
	local revived = state == "Downed" and beingRevivedNow()
	local shot = oneShot
	if shot and shot.name == "Guc" and shot.holding and (revived or speed > IDLE_BELOW) then
		stopOneShot()
	end
	updateOneShot()

	-- Clip lặp
	local name: string? = nil
	if state == "Downed" then
		if revived then
			name = "DuocCuu"
		elseif not (oneShot and (oneShot :: OneShot).name == "Guc") then
			name = "Bo"
		end
	elseif state == "Dead" then
		name = nil
	elseif reviving then
		name = "Cuu"
	elseif speed < IDLE_BELOW or state == "Hiding" then
		name = "Dung"
	else
		local mode = player:GetAttribute("MoveMode")
		name = if mode == "Run" and tracks.Chay then "Chay"
			elseif mode == "Slow" and tracks.DiCham then "DiCham"
			else "Di"
	end
	if name and tracks[name] == nil then
		name = nil
	end
	setLoop(name)
	if name and MOVING[name] then
		local rate = speed / baseSpeed[name]
		tracks[name]:AdjustSpeed(if name == "Bo" and speed < IDLE_BELOW then 0 else math.clamp(rate, MIN_RATE, MAX_RATE))
	end

	-- Khoá di chuyển
	local current = oneShot
	local shotLocks = current ~= nil and LOCK_ONESHOT[current.name] == true and not current.holding
	setLocked(reviving or revived or shotLocks)
end

function PlayerAnimation.Start()
	player.CharacterAdded:Connect(load)
	player.CharacterRemoving:Connect(function()
		clear()
	end)
	if player.Character then
		task.spawn(load, player.Character)
	end
	RunService.Heartbeat:Connect(step)
end

return PlayerAnimation