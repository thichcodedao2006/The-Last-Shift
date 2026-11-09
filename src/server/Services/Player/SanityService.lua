--!strict
-- Server giữ số sanity thật, ghi Attribute Sanity và MaxSanity lên Player (HUD chỉ đọc).
--   Change(p, delta, reason): mọi nguồn cộng trừ đi qua đây; về 0 thì PlayerState → Dead và phát Died.
--   Nguồn service này tự lo (B5.2, B5.3):
--     - Chỗ tối, tắt đèn: −1 mỗi DarkDrainEverySeconds liên tục (ra chỗ sáng hoặc bật đèn thì đếm lại).
--       Chỉ tính khi State = Alive: đang trốn, nằm bò hoặc ở khu an toàn thì không tính.
--     - Trong tủ (Locker, đã khuất): quá LockerGraceSeconds thì −LockerDrainPerSecond mỗi giây.
--     - Xong task: +TaskFinisherGain cho người làm bước cuối, +TaskHelperGain cho người giúp.
--     - Khu an toàn: +1 mỗi SafeZoneGainEverySeconds tới SafeZoneCap; trên mốc đó thì giữ nguyên.
--   Nằm bò trừ sanity do KnockdownService gọi Change (B6.2), không làm ở đây.
--   MaxSanity = Config.Sanity.Max × RoleService.Stat(p, "MaxSanity") (Thầy Cúng 1,25 → 125).
-- Lệnh debug: /debug sanity [set <số> | add <số> | full | info | watch] [tên người chơi]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local SanityService = {}

SanityService.Died = Signal.new() :: Signal.Signal<Player>

export type Tier = "High" | "Mid" | "Low" | "Zero"

local TICK_SECONDS = 0.25 -- nhịp kiểm tra các nguồn theo thời gian

type Track = {
	value: number,
	max: number,
	darkTime: number, -- giây liên tục ở chỗ tối không đèn, chưa đổi thành −1
	safeTime: number, -- giây ở khu an toàn, chưa đổi thành +1
	lockerSince: number?, -- os.clock() lúc khuất trong tủ; nil khi không ở tủ
	lockerDebt: number, -- phần lẻ của lượng trừ trong tủ, đủ 1 thì trừ
}

local services: { [string]: any } = {}
local tracks: { [Player]: Track } = {}
local watch = false -- /debug sanity watch: in mỗi lần sanity đổi

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function maxOf(p: Player): number
	local factor = services.RoleService.Stat(p, "MaxSanity")
	return Config.Sanity.Max * (if typeof(factor) == "number" and factor > 0 then factor else 1)
end

local function write(p: Player, track: Track)
	p:SetAttribute("Sanity", track.value)
	p:SetAttribute("MaxSanity", track.max)
end

-- Mức theo Config.Sanity.Tiers: High 70–max, Mid 30–69, Low 1–29, Zero 0. FX và Detection dùng chung
function SanityService.TierOf(value: number): Tier
	local tiers = Config.Sanity.Tiers
	if value >= tiers.High then
		return "High"
	elseif value >= tiers.Mid then
		return "Mid"
	elseif value >= tiers.Low then
		return "Low"
	end
	return "Zero"
end

function SanityService.Get(p: Player): number
	local track = tracks[p]
	return if track then track.value else Config.Sanity.Max
end

function SanityService.Tier(p: Player): Tier
	return SanityService.TierOf(SanityService.Get(p))
end

function SanityService.Change(p: Player, delta: number, reason: string)
	local track = tracks[p]
	if track == nil or delta == 0 or delta ~= delta then -- delta ~= delta: NaN
		return
	end
	if services.PlayerState.Get(p) == "Dead" then
		return
	end
	local old = track.value
	local new = math.clamp(old + delta, 0, track.max)
	if new == old then
		return
	end
	track.value = new
	write(p, track)
	if watch then
		print(`[SanityService] {p.Name}: {old} → {new} ({reason})`)
	end
	if new <= 0 then
		services.PlayerState.Request(p, "Dead", `sanity: {reason}`)
		services.TelemetryService.Log("SanityDied", { player = p.UserId, reason = reason })
		SanityService.Died:Fire(p)
	end
end

-- Đầy sanity, đếm lại mọi bộ đếm. NightDirector gọi ResetAll lúc bắt đầu đêm (sau khi gán role)
function SanityService.Reset(p: Player)
	local max = maxOf(p)
	local track: Track = {
		value = max,
		max = max,
		darkTime = 0,
		safeTime = 0,
		lockerSince = nil,
		lockerDebt = 0,
	}
	tracks[p] = track
	write(p, track)
end

function SanityService.ResetAll()
	for _, p in Players:GetPlayers() do
		SanityService.Reset(p)
	end
end

-- Nguồn theo sự kiện

local function onHidden(p: Player, hidden: boolean, _spot: Model?)
	local track = tracks[p]
	if track == nil then
		return
	end
	if hidden and services.HidingService.SpotKind(p) == "Locker" then
		track.lockerSince = os.clock()
		track.lockerDebt = 0
	elseif not hidden then
		track.lockerSince = nil
	end
end

local function onTaskDone(_taskId: string, finisher: Player, helpers: { Player })
	SanityService.Change(finisher, Config.Sanity.TaskFinisherGain, "task")
	for _, helper in helpers do
		if helper ~= finisher then
			SanityService.Change(helper, Config.Sanity.TaskHelperGain, "task-help")
		end
	end
end

-- Nguồn theo thời gian

local function tick(p: Player, track: Track, dt: number, now: number)
	local cfg = Config.Sanity
	local state = services.PlayerState.Get(p)
	if state == "Dead" then
		return
	end

	-- Tủ: quá thời gian ân hạn thì trừ dần
	local lockerSince = track.lockerSince
	if lockerSince and state == "Hiding" and now - lockerSince > cfg.LockerGraceSeconds then
		track.lockerDebt += dt * cfg.LockerDrainPerSecond
		if track.lockerDebt >= 1 then
			local whole = math.floor(track.lockerDebt)
			track.lockerDebt -= whole
			SanityService.Change(p, -whole, "locker")
		end
	end

	if state ~= "Alive" then
		track.darkTime = 0
		track.safeTime = 0
		return
	end
	local root = rootOf(p)
	if root == nil then
		return
	end

	-- Khu an toàn: hồi tới SafeZoneCap
	if p:GetAttribute("InSafeZone") == true then
		track.darkTime = 0
		if track.value < cfg.SafeZoneCap then
			track.safeTime += dt
			if track.safeTime >= cfg.SafeZoneGainEverySeconds then
				track.safeTime -= cfg.SafeZoneGainEverySeconds
				SanityService.Change(p, math.min(1, cfg.SafeZoneCap - track.value), "safezone")
			end
		else
			track.safeTime = 0
		end
		return
	end
	track.safeTime = 0

	-- Chỗ tối, tắt đèn
	if not services.LightingService.IsLit(root.Position) and not services.FlashlightService.IsOn(p) then
		track.darkTime += dt
		if track.darkTime >= cfg.DarkDrainEverySeconds then
			track.darkTime -= cfg.DarkDrainEverySeconds
			SanityService.Change(p, -1, "dark")
		end
	else
		track.darkTime = 0
	end
end

-- Lệnh debug

local function findPlayer(caller: Player, name: string?): Player?
	if name == nil then
		return caller
	end
	for _, p in Players:GetPlayers() do
		if string.lower(p.Name):find(string.lower(name), 1, true) then
			return p
		end
	end
	return nil
end

local function sanityCommand(caller: Player, action: string?, arg: string?, who: string?)
	if action == "set" or action == "add" then
		local amount = tonumber(arg)
		local target = findPlayer(caller, who)
		if amount == nil or target == nil then
			print("[Debug] /debug sanity set|add <số> [tên người chơi]")
			return
		end
		local delta = if action == "set" then amount - SanityService.Get(target) else amount
		SanityService.Change(target, delta, "debug")
		print(`[Debug] Sanity {target.Name} = {SanityService.Get(target)}`)
	elseif action == "full" then
		local target = findPlayer(caller, arg)
		if target then
			SanityService.Change(target, math.huge, "debug")
		end
	elseif action == "watch" then
		watch = not watch
		print(`[Debug] In thay đổi sanity: {if watch then "bật" else "tắt"}`)
	else
		local now = os.clock()
		for p, track in tracks do
			local locker = if track.lockerSince then string.format("%.0fs", now - track.lockerSince) else "—"
			print(
				`[Debug] {p.Name}: {track.value}/{track.max} · {SanityService.TierOf(track.value)}`
					.. ` · tối {string.format("%.1f", track.darkTime)}s · an toàn {string.format("%.1f", track.safeTime)}s`
					.. ` · tủ {locker}`
			)
		end
	end
end

function SanityService.Init(s: { [string]: any })
	services = s
end

function SanityService.Start()
	services.HidingService.Changed:Connect(onHidden)
	services.TaskService.TaskDone:Connect(onTaskDone)
	services.DebugService.Register("sanity", sanityCommand)

	Players.PlayerAdded:Connect(SanityService.Reset)
	Players.PlayerRemoving:Connect(function(p: Player)
		tracks[p] = nil
	end)
	for _, p in Players:GetPlayers() do
		if tracks[p] == nil then
			SanityService.Reset(p)
		end
	end

	local last = os.clock()
	while true do
		task.wait(TICK_SECONDS)
		local now = os.clock()
		local dt = now - last
		last = now
		for p, track in tracks do
			tick(p, track, dt, now)
		end
	end
end

return SanityService