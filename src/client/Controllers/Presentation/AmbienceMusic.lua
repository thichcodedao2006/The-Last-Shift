--!strict
-- Controllers/Presentation/AmbienceMusic (cụm K7 Trình bày, phía client)
-- Quản lý nhạc nền ambience theo đêm, quái ở gần và trận boss Shade.
-- Luật nghiêm ngặt: tại mọi thời điểm chỉ phát tối đa 1 bài (0 hoặc 1); khi đổi trạng thái, bài cũ mờ tắt hẳn
-- về 0 rồi bài mới mới mờ vào, không bao giờ phát chồng hai bài ambience music.
-- Thứ tự ưu tiên:
--   1. Boss Shade: Player.BossIn == true và BossState.Phase là "Fight" / "Retry" → phát lặp AudioDefs.Music.BossShade.
--   2. Quái ở gần: quái (Guard/Intruder) vào trong Config.Music.MonsterEnterRange (hoặc đang bị dí) → phát ngẫu nhiên
--      trong NearMonster của đêm; chỉ tắt sau khi đứng xa hơn MonsterExitRange đủ MonsterLingerSeconds giây rồi mờ dần.
--   3. Ambience chính theo đêm (Đêm 1 và Đêm 2 tách riêng, không trộn): phát ngẫu nhiên 1 bài hết trọn bài,
--      rồi nghỉ một khoảng lặng ngẫu nhiên (Config.Music.GapSeconds, kiểu Minecraft) trước khi gọi bài khác.
-- Dữ liệu bài ở Shared/Defs/AudioDefs.Music; thông số khoảng cách, thời gian ở Shared/Config.Music.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AudioDefs = require(ReplicatedStorage.Shared.Defs.AudioDefs)
local Config = require(ReplicatedStorage.Shared.Config)
local Audio = require(script.Parent.Audio)

type Mode = "None" | "Main" | "Danger" | "Boss"

local M = Config.Music
local player = Players.LocalPlayer

local AmbienceMusic = {}

local nightState: Instance? = nil
local bossState: Instance? = nil

-- Chỉ một khe phát duy nhất để bảo đảm không bao giờ có 2 bài ambience music chạy cùng lúc
local activeHandle: Audio.Handle? = nil
local activeMode: Mode = "None"
local activeNight = 0
local level = 0
local fadingOut = false
local fadeInSeconds = M.MainFadeInSeconds
local fadeOutSeconds = M.MainFadeOutSeconds

-- Theo dõi quái ở gần (có hysteresis + giữ thêm một lúc sau khi đã đi đủ xa)
local monsterNear = false
local farSince: number? = nil

-- Lịch phát kiểu Minecraft cho nhạc nền chính & chống lặp liên tiếp cùng 1 bài
local wasNightRunning = false
local nextMainAt = math.huge
local retryAt = 0
local lastTrack: { [string]: string } = {}

local function randomRange(bounds: { number }): number
	local lo = bounds[1] or 0
	local hi = bounds[2] or lo
	if hi <= lo then
		return lo
	end
	return lo + math.random() * (hi - lo)
end

local function isShadeKind(kind: string): boolean
	return string.sub(kind, 1, 5) == "Shade"
end

-- Quái thường (Guard / Intruder) gần camera nhất; bỏ qua Shade vì Shade có nhạc boss riêng
local function nearestMonster(origin: Vector3): number
	local best = math.huge
	for _, child in workspace:GetChildren() do
		if child:IsA("Model") then
			local kind = child:GetAttribute("Kind")
			if typeof(kind) == "string" and not isShadeKind(kind) then
				local root = child:FindFirstChild("HumanoidRootPart")
				local pos = if root and root:IsA("BasePart") then root.Position else child:GetPivot().Position
				best = math.min(best, (pos - origin).Magnitude)
			end
		end
	end
	return best
end

local function isChasedByRegularMonster(): boolean
	local kind = player:GetAttribute("ChasedBy")
	return typeof(kind) == "string" and kind ~= "" and not isShadeKind(kind)
end

local function currentNight(): number
	local n = if nightState then nightState:GetAttribute("Night") else nil
	return if typeof(n) == "number" then n else Config.Dev.Night
end

local function isBossActive(): boolean
	if player:GetAttribute("BossIn") ~= true or bossState == nil then
		return false
	end
	local phase = bossState:GetAttribute("Phase")
	return phase == "Fight" or phase == "Retry"
end

local function updateMonsterNear(now: number, canDetect: boolean)
	if not canDetect or player:GetAttribute("State") == "Dead" then
		monsterNear = false
		farSince = nil
		return
	end
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local chased = isChasedByRegularMonster()
	local distance = nearestMonster(camera.CFrame.Position)
	if not monsterNear then
		if chased or distance <= M.MonsterEnterRange then
			monsterNear = true
			farSince = nil
		end
	else
		if chased or distance <= M.MonsterExitRange then
			farSince = nil
		else
			if farSince == nil then
				farSince = now
			end
			if now - (farSince :: number) >= M.MonsterLingerSeconds then
				monsterNear = false
				farSince = nil
			end
		end
	end
end

-- Chọn ngẫu nhiên 1 bài trong danh sách, tránh lặp đúng bài vừa phát ngay trước đó (khi có >= 2 bài)
local function pickTrack(pool: { string }, key: string): string?
	local count = #pool
	if count == 0 then
		return nil
	end
	if count == 1 then
		lastTrack[key] = pool[1]
		return pool[1]
	end
	local previous = lastTrack[key]
	local candidates: { string } = {}
	for _, id in pool do
		if id ~= previous then
			table.insert(candidates, id)
		end
	end
	local list = if #candidates > 0 then candidates else pool
	local chosen = list[math.random(#list)]
	lastTrack[key] = chosen
	return chosen
end

local function clearSlot(now: number, endedNaturally: boolean)
	local oldMode = activeMode
	activeHandle = nil
	activeMode = "None"
	activeNight = 0
	level = 0
	fadingOut = false
	if oldMode == "Main" and endedNaturally then
		nextMainAt = now + randomRange(M.GapSeconds)
	elseif oldMode == "Danger" then
		nextMainAt = math.max(nextMainAt, now + randomRange(M.AfterMonsterGapSeconds))
	elseif oldMode == "Boss" then
		nextMainAt = math.max(nextMainAt, now + randomRange(M.GapSeconds))
	end
end

local function startTrack(mode: Mode, id: string, night: number, fadeIn: number, fadeOut: number, now: number)
	if activeHandle ~= nil then
		return
	end
	local handle = Audio.Play2D(id)
	if handle == nil then
		if mode == "Main" then
			nextMainAt = now + randomRange(M.GapSeconds)
		else
			retryAt = now + 5
		end
		return
	end
	handle:SetVolume(0)
	activeHandle = handle
	activeMode = mode
	activeNight = night
	level = 0
	fadingOut = false
	fadeInSeconds = math.max(fadeIn, 0.05)
	fadeOutSeconds = math.max(fadeOut, 0.05)
end

local function tryStartDesired(desired: Mode, night: number, now: number)
	if activeHandle ~= nil or desired == "None" or now < retryAt then
		return
	end
	if desired == "Boss" then
		startTrack("Boss", AudioDefs.Music.BossShade, night, M.BossFadeInSeconds, M.BossFadeOutSeconds, now)
		return
	end
	local spec = AudioDefs.Music.ByNight[night]
	if spec == nil then
		return
	end
	if desired == "Danger" then
		local id = pickTrack(spec.NearMonster, `Danger_{night}`)
		if id then
			startTrack("Danger", id, night, M.MonsterFadeInSeconds, M.MonsterFadeOutSeconds, now)
		end
	elseif desired == "Main" and now >= nextMainAt then
		local id = pickTrack(spec.Main, `Main_{night}`)
		if id then
			startTrack("Main", id, night, M.MainFadeInSeconds, M.MainFadeOutSeconds, now)
		end
	end
end

local function stepAudio(dt: number, now: number, desired: Mode, night: number)
	local handle = activeHandle
	if handle ~= nil then
		-- Bài không lặp đã phát hết (hoặc quá giờ tải)
		if not handle:IsAlive() then
			clearSlot(now, true)
			tryStartDesired(desired, night, now)
			return
		end

		local nightChanged = (activeMode == "Main" or activeMode == "Danger") and activeNight ~= night
		local mustStop = desired ~= activeMode or nightChanged
		if mustStop then
			fadingOut = true
		elseif fadingOut then
			-- Đang mờ tắt nhưng trạng thái quay lại đúng chế độ đang phát (vd quái lại tiến vào gần) → mờ to lại mượt
			fadingOut = false
		end

		if fadingOut then
			level = math.max(0, level - dt / fadeOutSeconds)
			handle:SetVolume(level * M.Volume)
			if level <= 0 then
				handle:Stop()
				clearSlot(now, false)
				-- Đã tắt hẳn bài cũ (còn 0 bài) → nếu có trạng thái mới cần phát thì mở ngay
				tryStartDesired(desired, night, now)
			end
		elseif handle:IsPlaying() and level < 1 then
			-- Chỉ bắt đầu tăng âm lượng khi file đã tải xong và bắt đầu chạy để mờ vào mượt từ 0
			level = math.min(1, level + dt / fadeInSeconds)
			handle:SetVolume(level * M.Volume)
		end
		return
	end

	tryStartDesired(desired, night, now)
end

-- Kiểm tra mã nhạc khai báo trong AudioDefs.Music có nằm trong AudioDefs.Sounds không
local function checkIds()
	local function check(where: string, id: string)
		if AudioDefs.Sounds[id] == nil then
			warn(`[AmbienceMusic] AudioDefs.Music.{where} dùng "{id}" nhưng Sounds không có id này`)
		end
	end
	check("BossShade", AudioDefs.Music.BossShade)
	for night, spec in AudioDefs.Music.ByNight do
		for _, id in spec.Main do
			check(`ByNight[{night}].Main`, id)
		end
		for _, id in spec.NearMonster do
			check(`ByNight[{night}].NearMonster`, id)
		end
	end
end

function AmbienceMusic.Start()
	checkIds()
	nightState = ReplicatedStorage:WaitForChild("NightState")
	bossState = ReplicatedStorage:FindFirstChild("BossState")
	if bossState == nil then
		task.spawn(function()
			bossState = ReplicatedStorage:WaitForChild("BossState", 30)
		end)
	end

	local checkTimer = M.CheckSeconds
	RunService.Heartbeat:Connect(function(dt: number)
		local now = os.clock()
		local phase = if nightState then nightState:GetAttribute("Phase") else nil
		local ended = phase == "Ended"
		local startAt = if nightState then nightState:GetAttribute("StartAt") else nil
		local nightRunning = (phase == "Night" or phase == "Gate") and startAt == nil
		local bossActive = not ended and isBossActive()

		if nightRunning and not wasNightRunning then
			nextMainAt = now + randomRange(M.InitialDelaySeconds)
		elseif not nightRunning and wasNightRunning then
			nextMainAt = math.huge
		end
		wasNightRunning = nightRunning

		checkTimer += dt
		if checkTimer >= M.CheckSeconds then
			checkTimer = 0
			updateMonsterNear(now, nightRunning and not bossActive)
		end

		local desired: Mode = "None"
		if bossActive then
			desired = "Boss"
		elseif nightRunning and monsterNear then
			desired = "Danger"
		elseif nightRunning then
			desired = "Main"
		end

		stepAudio(dt, now, desired, currentNight())
	end)
end

return AmbienceMusic
