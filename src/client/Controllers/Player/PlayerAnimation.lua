--!strict
-- Controllers/Player/PlayerAnimation (bản 3 · R15 + gói nhân vật v1.3 · 02/12)
-- Thay bản 2 (viết cho rig mesh BaoVe_Rig). Id anim lấy từ ReplicatedStorage/HoatAnhNguoiChoi (HA.Id).
--
-- Đi / chạy / đứng / nhảy: để Animate R15 mặc định của Roblox lo. Module này chỉ đè lên khi cần:
--   Bị bắt (State -> Downed)         : BiTom (1 lần), sau đó NamBo (nằm yên) / BoTruon (bò, theo tốc độ)
--   Có đồng đội giữ E cứu mình       : DuocCuu (lặp)
--   Được cứu xong (giữ đủ E)         : DuocCuuDay (1 lần)
--   Tự đứng dậy (hết giờ / debug)    : DungDay (1 lần)
--   Mình giữ E cứu người khác        : CuuDongDoi (lặp) -> CuuKeoDay (1 lần) khi cứu xong; bị ngắt thì dừng ngay
--   Chết                             : dừng hết
-- Anim phát trên Animator của Humanoid ở client chủ nhân vật nên tự replicate cho người khác thấy.
-- Khoá điều khiển khi: đang cứu, đang được cứu, đang phát BiTom / DuocCuuDay / DungDay / CuuKeoDay.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local HA = require(ReplicatedStorage:WaitForChild("HoatAnhNguoiChoi")) :: any

local FADE = 0.2              -- giây chuyển giữa 2 anim
local IDLE_BELOW = 0.5        -- stud/giây: chậm hơn thì coi như nằm yên
local MIN_RATE, MAX_RATE = 0.4, 1.4
local CRAWL_BASE = 7          -- stud/giây mà anim BoTruon được làm (GDD 4.8)
local DONE_GRACE = 0.15       -- giây: InteractId xoá sát InteractEnd vẫn tính là cứu xong
local REVIVED_MEMORY = 0.5    -- giây: vừa có người cứu trước khi đứng dậy thì coi là "được cứu"
local REVIVE_TAG = "Revivable"

local P = Enum.AnimationPriority
type Clip = { looped: boolean, priority: Enum.AnimationPriority }
local CLIPS: { [string]: Clip } = {
	BiTom = { looped = false, priority = P.Action3 },
	NamBo = { looped = true, priority = P.Action },
	BoTruon = { looped = true, priority = P.Action },
	DuocCuu = { looped = true, priority = P.Action2 },
	DuocCuuDay = { looped = false, priority = P.Action3 },
	DungDay = { looped = false, priority = P.Action3 },
	CuuDongDoi = { looped = true, priority = P.Action2 },
	CuuKeoDay = { looped = false, priority = P.Action3 },
}
local LOCK_ONESHOT = { BiTom = true, DuocCuuDay = true, DungDay = true, CuuKeoDay = true }

local PlayerAnimation = {}

local player = Players.LocalPlayer
local tracks: { [string]: AnimationTrack } = {}
local loop: string? = nil
local oneShot: string? = nil
local humanoid: Humanoid? = nil
local root: BasePart? = nil
local lastState: any = nil
local wasReviving = false
local reviveEnd = 0
local lastRevivedAt = -math.huge
local locked = false

local function crawlBase(): number
	local s = (Config :: any).Stamina
	local v = if s then s.CrawlSpeed else nil
	return if typeof(v) == "number" and v > 0 then v else CRAWL_BASE
end

-- Bật/tắt điều khiển của PlayerModule mặc định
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

local function clear()
	for _, track in tracks do
		track:Stop(0)
	end
	table.clear(tracks)
	loop, oneShot = nil, nil
	humanoid, root = nil, nil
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
	if hum.RigType ~= Enum.HumanoidRigType.R15 then
		warn(`[PlayerAnimation] {model.Name} không phải R15, anim v1.3 sẽ không khớp`)
	end
	local animator = hum:FindFirstChildOfClass("Animator") or hum:WaitForChild("Animator", 5)
	if animator == nil or not animator:IsA("Animator") then
		warn(`[PlayerAnimation] {model.Name}: không tìm thấy Animator`)
		return
	end
	for name, clip in CLIPS do
		local id = HA.Id[name]
		if typeof(id) ~= "number" or id == 0 then
			warn(`[PlayerAnimation] chưa có id cho {name} trong HoatAnhNguoiChoi`)
			continue
		end
		local anim = Instance.new("Animation")
		anim.Name = name
		anim.AnimationId = "rbxassetid://" .. tostring(id)
		local ok, track = pcall(function()
			return (animator :: Animator):LoadAnimation(anim)
		end)
		if ok and track then
			track.Looped = clip.looped
			track.Priority = clip.priority
			tracks[name] = track
		else
			warn(`[PlayerAnimation] không nạp được {name} ({anim.AnimationId})`)
		end
	end
	humanoid, root = hum, r
	lastState = player:GetAttribute("State")
end

local function stopOneShot()
	if oneShot and tracks[oneShot] then
		tracks[oneShot]:Stop(FADE)
	end
	oneShot = nil
end

local function playOneShot(name: string)
	stopOneShot()
	local track = tracks[name]
	if track then
		track:Play(FADE)
		oneShot = name
	end
end

local function setLoop(name: string?)
	if name == loop then
		return
	end
	if loop and tracks[loop] then
		tracks[loop]:Stop(FADE)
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
	local character = player.Character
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

local function step()
	local r = root
	if r == nil or r.Parent == nil then
		return
	end
	local v = r.AssemblyLinearVelocity
	local speed = Vector3.new(v.X, 0, v.Z).Magnitude
	local state = player:GetAttribute("State")

	local revived = state == "Downed" and beingRevivedNow()
	if revived then
		lastRevivedAt = os.clock()
	end

	-- Đổi State
	if state ~= lastState then
		if state == "Downed" then
			playOneShot("BiTom")
		elseif lastState == "Downed" and state == "Alive" then
			setLoop(nil)
			playOneShot(if os.clock() - lastRevivedAt < REVIVED_MEMORY then "DuocCuuDay" else "DungDay")
		elseif state == "Dead" then
			stopOneShot()
			setLoop(nil)
		end
		lastState = state
	end

	-- Người cứu
	local reviving = state == "Alive" and revivingNow()
	if reviving and not wasReviving then
		local finish = player:GetAttribute("InteractEnd")
		reviveEnd = if typeof(finish) == "number" then finish else 0
	elseif wasReviving and not reviving then
		if state == "Alive" and workspace:GetServerTimeNow() >= reviveEnd - DONE_GRACE then
			playOneShot("CuuKeoDay")
		end
	end
	wasReviving = reviving

	-- Clip 1 lần đã chạy xong
	if oneShot and (tracks[oneShot] == nil or not tracks[oneShot].IsPlaying) then
		oneShot = nil
	end
	-- Có người tới cứu thì bỏ BiTom để vào DuocCuu ngay
	if revived and oneShot == "BiTom" then
		stopOneShot()
	end

	-- Clip lặp
	local name: string? = nil
	if state == "Downed" then
		if revived then
			name = "DuocCuu"
		elseif speed > IDLE_BELOW and tracks.BoTruon then
			name = "BoTruon"
		else
			name = "NamBo"
		end
	elseif state == "Alive" and reviving then
		name = "CuuDongDoi"
	end
	if name and tracks[name] == nil then
		name = nil
	end
	setLoop(name)
	if name == "BoTruon" then
		tracks.BoTruon:AdjustSpeed(math.clamp(speed / crawlBase(), MIN_RATE, MAX_RATE))
	end

	-- Khoá di chuyển
	local shotLocks = oneShot ~= nil and LOCK_ONESHOT[oneShot :: string] == true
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