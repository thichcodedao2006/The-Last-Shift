--!strict
-- Shared/PlayerData: dữ liệu vĩnh viễn của người chơi: lương, XP, đêm đã mở
-- Chỉ dùng ở server. Lobby và Map cùng require module này nên đọc ghi cùng một bản ghi.
--
-- Khóa phiên: bản ghi có Lock = { JobId, Time }. Server đang giữ người chơi thì giữ khóa, server khác chờ.
-- Trước khi teleport phải gọi Release để nhả khóa cho place bên kia; teleport lỗi thì Load lại.
-- Studio chưa bật "Enable Studio Access to API Services" thì dùng dữ liệu tạm trong bộ nhớ, không lưu.
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

assert(RunService:IsServer(), "[PlayerData] Chỉ dùng ở server")

local STORE_NAME = "PlayerData_v1"
local LOCK_TTL_SECONDS = 150 -- khóa không được làm mới quá lâu thì coi như server cũ đã chết
local AUTOSAVE_SECONDS = 60 -- lưu định kỳ, đồng thời làm mới khóa
local LOAD_ATTEMPTS = 6 -- lần cuối vẫn bị khóa thì giành khóa
local LOAD_RETRY_SECONDS = 3
local CLOSE_TIMEOUT_SECONDS = 25
local MAX_NIGHT = 3
local MAX_LOADOUT = 2 -- khớp Config.Items.Slots

-- Studio có JobId rỗng: tự tạo một mã để khóa phiên vẫn phân biệt được
local JOB_ID = if game.JobId ~= "" then game.JobId else "studio-" .. HttpService:GenerateGUID(false)

export type Data = {
	Version: number,
	Money: number,
	XP: number,
	UnlockedNight: number,
	Loadout: { string }, -- đồ mua ở lobby, mang vào đêm sau (Tiến 18/12, ShopService / LoadoutService)
}

local PlayerData = {}

local store: DataStore? = nil
local offline = false
local cache: { [Player]: Data } = {}
local releasing: { [Player]: boolean } = {}
local started = false

local function defaultData(): Data
	return {
		Version = 1,
		Money = 150, -- người mới bắt đầu với 150 lương (đủ 1 món rẻ ở shop)
		XP = 0,
		UnlockedNight = 1, -- đêm cao nhất được chơi
		Loadout = {},
	}
end

-- Bản ghi cũ thiếu hoặc sai kiểu trường nào thì lấy giá trị mặc định
local function fill(raw: any): Data
	local data = defaultData()
	if typeof(raw) == "table" then
		for key, value in defaultData() :: any do
			if typeof(raw[key]) == typeof(value) then
				(data :: any)[key] = raw[key]
			end
		end
	end
	data.UnlockedNight = math.clamp(math.floor(data.UnlockedNight), 1, MAX_NIGHT)
	-- Loadout: chỉ giữ chuỗi, tối đa MAX_LOADOUT món (mã món do ShopService kiểm)
	local loadout = {}
	for _, id in data.Loadout do
		if typeof(id) == "string" and #loadout < MAX_LOADOUT then
			table.insert(loadout, id)
		end
	end
	data.Loadout = loadout
	return data
end

local function keyOf(p: Player): string
	return `u_{p.UserId}`
end

-- Chép ra attribute để client đọc (HUD lobby) mà không cần Remote
local function mirror(p: Player, data: Data)
	p:SetAttribute("Money", data.Money)
	p:SetAttribute("XP", data.XP)
	p:SetAttribute("UnlockedNight", data.UnlockedNight)
	p:SetAttribute("Loadout", table.concat(data.Loadout, ",")) -- "PinDuPhong,BangGac" cho UI shop
end

local function lockIsLive(lock: any, now: number): boolean
	return typeof(lock) == "table" and lock.JobId ~= JOB_ID and now - (tonumber(lock.Time) or 0) < LOCK_TTL_SECONDS
end

-- Ghi cache xuống DataStore. release = true thì nhả khóa
local function write(p: Player, data: Data, release: boolean): boolean
	if offline or store == nil then
		return true
	end
	local state = { lost = false }
	local ok, err = pcall(function()
		(store :: DataStore):UpdateAsync(keyOf(p), function(record: any)
			state.lost = false
			local rec = if typeof(record) == "table" then record else {}
			local lock = rec.Lock
			if typeof(lock) == "table" and lock.JobId ~= JOB_ID then
				state.lost = true
				return nil -- server khác đã giành phiên: không ghi đè dữ liệu mới hơn của họ
			end
			rec.Data = data
			rec.Lock = if release then nil else { JobId = JOB_ID, Time = os.time() }
			return rec, { p.UserId }
		end)
	end)
	if not ok then
		warn(`[PlayerData] Lỗi lưu {p.Name}: {err}`)
		return false
	end
	if state.lost then
		warn(`[PlayerData] Phiên của {p.Name} đã sang server khác, bỏ lần lưu này`)
	end
	return true
end

-- Tải và giữ khóa. Trả về nil nếu người chơi đã rời hoặc không tải được
function PlayerData.Load(p: Player): Data?
	local existing = cache[p]
	if existing then
		return existing
	end
	if offline or store == nil then
		local data = defaultData()
		cache[p] = data
		mirror(p, data)
		return data
	end

	for attempt = 1, LOAD_ATTEMPTS do
		if p.Parent == nil then
			return nil
		end
		local steal = attempt == LOAD_ATTEMPTS
		local result: { data: Data?, lockedBy: string? } = {}
		local ok, err = pcall(function()
			(store :: DataStore):UpdateAsync(keyOf(p), function(record: any)
				result.data = nil
				result.lockedBy = nil
				local rec = if typeof(record) == "table" then record else {}
				local now = os.time()
				if not steal and lockIsLive(rec.Lock, now) then
					result.lockedBy = tostring(rec.Lock.JobId)
					return nil -- hủy ghi, chờ server kia nhả khóa
				end
				local data = fill(rec.Data)
				rec.Data = data
				rec.Lock = { JobId = JOB_ID, Time = now }
				result.data = data
				return rec, { p.UserId }
			end)
		end)
		local data = result.data
		if ok and data then
			cache[p] = data
			if p.Parent == nil then
				task.spawn(PlayerData.Release, p) -- rời trong lúc tải: nhả khóa ngay
				return nil
			end
			mirror(p, data)
			return data
		elseif ok then
			warn(`[PlayerData] {p.Name} đang được server {result.lockedBy} giữ, thử lại ({attempt}/{LOAD_ATTEMPTS})`)
		else
			warn(`[PlayerData] Lỗi tải {p.Name} ({attempt}/{LOAD_ATTEMPTS}): {err}`)
		end
		task.wait(LOAD_RETRY_SECONDS)
	end
	return nil
end

function PlayerData.Get(p: Player): Data?
	return cache[p]
end

-- Sửa dữ liệu trong bộ nhớ; autosave hoặc Release sẽ ghi xuống
function PlayerData.Update(p: Player, fn: (Data) -> ()): boolean
	local data = cache[p]
	if data == nil then
		return false
	end
	fn(data)
	data.UnlockedNight = math.clamp(math.floor(data.UnlockedNight), 1, MAX_NIGHT)
	mirror(p, data)
	return true
end

function PlayerData.Save(p: Player): boolean
	local data = cache[p]
	if data == nil or releasing[p] then
		return false
	end
	return write(p, data, false)
end

-- Lưu lần cuối, nhả khóa và bỏ khỏi bộ nhớ. Gọi trước khi teleport và khi người chơi rời
function PlayerData.Release(p: Player)
	local data = cache[p]
	if data == nil or releasing[p] then
		return
	end
	releasing[p] = true
	for attempt = 1, 3 do
		if write(p, data, true) then
			break
		end
		task.wait(attempt)
	end
	cache[p] = nil
	releasing[p] = nil
end

function PlayerData.Start()
	if started then
		return
	end
	started = true

	local ok, result = pcall(DataStoreService.GetDataStore, DataStoreService, STORE_NAME)
	if ok then
		store = result
		if RunService:IsStudio() then
			-- Studio chưa bật API Services thì mọi lệnh DataStore đều lỗi: thử trước một lần
			local probeOk = pcall(function()
				(store :: DataStore):GetAsync("__probe")
			end)
			offline = not probeOk
		end
	else
		offline = true
	end
	if offline then
		warn("[PlayerData] Không dùng được DataStore (Studio chưa bật API Services?). Dữ liệu chỉ tạm trong bộ nhớ, không lưu")
	end

	local function onJoin(p: Player)
		local data = PlayerData.Load(p)
		if data == nil and p.Parent ~= nil then
			p:Kick("Không tải được dữ liệu. Bạn vào lại game giúp nhé.")
		end
	end
	Players.PlayerAdded:Connect(onJoin)
	for _, p in Players:GetPlayers() do
		task.spawn(onJoin, p)
	end
	Players.PlayerRemoving:Connect(PlayerData.Release)

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for p in cache do
				task.spawn(PlayerData.Save, p)
			end
		end
	end)

	game:BindToClose(function()
		local pending = 0
		for p in cache do
			pending += 1
			task.spawn(function()
				PlayerData.Release(p)
				pending -= 1
			end)
		end
		local deadline = os.clock() + CLOSE_TIMEOUT_SECONDS
		while pending > 0 and os.clock() < deadline do
			task.wait(0.2)
		end
	end)
end

return PlayerData