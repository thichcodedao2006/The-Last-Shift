--!strict
-- Shared/Net: mọi Remote của place Night đi qua đây 
-- Server: tạo Remote từ Remotes, kiểm tần suất và kiểu trước khi gọi handler.
-- Client: gửi lên bằng Net.Fire, nghe bằng Net.OnClient.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = require(script.Remotes)

local IS_SERVER = RunService:IsServer()
local FOLDER_NAME = "Remotes"
local MAX_STRING_LENGTH = 200
local LOG_EVERY_SECONDS = 5 

local Net = {}

type Handler = (p: Player, ...any) -> ()
type Bucket = { tokens: number, last: number }

local remotes: { [string]: any } = {}                       -- tên → RemoteEvent / UnreliableRemoteEvent
local handlers: { [string]: Handler } = {}                  -- tên → hàm xử lý ở server
local buckets: { [Player]: { [string]: Bucket } } = {}      -- hũ kẹo của từng người, từng Remote
local lastLog: { [string]: number } = {}

-- Lấy Remote theo tên. Client chờ nếu server chưa tạo xong.
local function getRemote(name: string): any
	local remote = remotes[name]
	if remote then
		return remote
	end
	assert(Remotes[name], `[Net] Không có Remote "{name}" trong Shared/Net/Remotes`)
	remote = ReplicatedStorage:WaitForChild(FOLDER_NAME):WaitForChild(name)
	remotes[name] = remote
	return remote
end

-- Phía server: kiểm tra gói tin

-- Số hữu hạn: loại NaN (NaN ~= NaN) và vô cực, hack hay gửi để làm hỏng phép tính
local function isFinite(n: number): boolean
	return n == n and n ~= math.huge and n ~= -math.huge
end

-- Đúng số lượng tham số, đúng kiểu từng cái, và giá trị không độc hại
local function validArgs(spec: Remotes.RemoteSpec, ...: any): boolean
	if select("#", ...) ~= #spec.args then
		return false
	end
	for i, expected in spec.args do
		local value = select(i, ...)
		if typeof(value) ~= expected then
			return false
		end
		if expected == "number" and not isFinite(value) then
			return false
		elseif expected == "Vector3" and not (isFinite(value.X) and isFinite(value.Y) and isFinite(value.Z)) then
			return false
		elseif expected == "string" and #value > MAX_STRING_LENGTH then
			return false
		end
	end
	return true
end

-- Hũ kẹo: còn kẹo thì lấy 1 viên và cho qua
local function allow(p: Player, name: string, perSecond: number): boolean
	if perSecond <= 0 then
		return false -- Remote chiều server → client: client không được gửi
	end
	local now = os.clock()
	local perPlayer = buckets[p]
	if perPlayer == nil then
		perPlayer = {}
		buckets[p] = perPlayer
	end
	local bucket = perPlayer[name]
	if bucket == nil then
		bucket = { tokens = perSecond, last = now }
		perPlayer[name] = bucket
	end
	-- nạp thêm kẹo theo thời gian đã trôi qua, không quá đầy hũ
	bucket.tokens = math.min(perSecond, bucket.tokens + (now - bucket.last) * perSecond)
	bucket.last = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

-- Ghi log gói bị bỏ, nhưng không để hack dội 10.000 dòng vào Output
local function logDrop(p: Player, name: string, reason: string)
	local key = `{p.UserId}:{name}:{reason}`
	local now = os.clock()
	if (lastLog[key] or -math.huge) + LOG_EVERY_SECONDS > now then
		return
	end
	lastLog[key] = now
	warn(`[Net] Bỏ gói {name} từ {p.Name}: {reason}`)
end

local function onServerEvent(name: string, spec: Remotes.RemoteSpec, p: Player, ...: any)
	if not allow(p, name, spec.perSecond) then
		logDrop(p, name, "gửi quá nhanh hoặc Remote không cho client gửi")
		return
	end
	if not validArgs(spec, ...) then
		logDrop(p, name, "sai kiểu dữ liệu")
		return
	end
	local handler = handlers[name]
	if handler then
		handler(p, ...)
	end
end

-- Server tạo mọi Remote ngay lần đầu Net được require
local function createRemotes()
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	for name, spec in Remotes do
		local remote: any = Instance.new(spec.kind)
		remote.Name = name
		-- Nối ngay từ đầu, kể cả Remote chưa ai đăng ký handler:
		-- gói tới mà chưa có handler thì bỏ, không để Roblox xếp hàng chờ
		remote.OnServerEvent:Connect(function(p: Player, ...: any)
			onServerEvent(name, spec, p, ...)
		end)
		remote.Parent = folder
		remotes[name] = remote
	end
	folder.Parent = ReplicatedStorage

	Players.PlayerRemoving:Connect(function(p)
		buckets[p] = nil
	end)
end

if IS_SERVER then
	createRemotes()
end

-- API phía server (hợp đồng 4.1)

function Net.OnServer(name: string, fn: Handler)
	assert(IS_SERVER, "[Net] OnServer chỉ dùng ở server")
	assert(Remotes[name], `[Net] Không có Remote "{name}" trong Shared/Net/Remotes`)
	assert(handlers[name] == nil, `[Net] Remote "{name}" đã có handler; mỗi Remote chỉ một cụm xử lý`)
	handlers[name] = fn
end

function Net.FireClient(name: string, p: Player, ...: any)
	assert(IS_SERVER, "[Net] FireClient chỉ dùng ở server")
	getRemote(name):FireClient(p, ...)
end

function Net.FireAll(name: string, ...: any)
	assert(IS_SERVER, "[Net] FireAll chỉ dùng ở server")
	getRemote(name):FireAllClients(...)
end

-- API phía client

function Net.Fire(name: string, ...: any)
	assert(not IS_SERVER, "[Net] Fire chỉ dùng ở client")
	local spec = Remotes[name]
	assert(spec, `[Net] Không có Remote "{name}" trong Shared/Net/Remotes`)
	assert(spec.perSecond > 0, `[Net] Client không được gửi Remote "{name}"`)
	getRemote(name):FireServer(...)
end

function Net.OnClient(name: string, fn: (...any) -> ()): RBXScriptConnection
	assert(not IS_SERVER, "[Net] OnClient chỉ dùng ở client")
	return getRemote(name).OnClientEvent:Connect(fn)
end

return Net