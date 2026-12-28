--!strict
-- Cảnh kinh dị gắn với task (K5, 26/12). Config.TaskScare.
--   Shelf  File the records, đang xếp hồ sơ (MG7): bước chân dừng sau lưng, xong quay lại thì cửa vừa đóng.
--   Knock  Lock up the block và File the records, đang bẻ khoá (MG8): có người gõ lại từ bên trong.
--   Taps   Shut off the taps, khoá vòi cuối: mọi vòi tự mở lại, chảy nước đen.
--   Bike   Return the car keys, vừa rút chìa: đèn xe tự bật, có bóng người trong luồng đèn.
--   Flood  Turn off the floodlights, kéo cầu dao xong: đèn tắt từng cột, bóng người mỗi lần chớp lại gần hơn.
--   Speakers → Stage  Shut down the speakers: loa vẫn thì thầm sau khi tắt tủ điện, thu micro thì bóng người hiện trên sân khấu.
--   Behind   xếp xong hồ sơ hay thùng, xoá xong bảng: quay ra thấy ma đứng sau lưng rồi tan (28/12, cả hai đêm).
--   Relight  bấm xong công tắc: đèn phòng (Tidy the classroom), quạt (Turn off the fans, Platoon 9 room), cầu dao tầng 2
--            (Platoon 9 room): đèn tự sáng lại một nhịp, có ma đứng trong phòng (28/12).
--   Behind, Relight có tỉ lệ riêng (Chances), gieo mỗi lần xong node tới khi gặp một lần, theo giới hạn "chỉ thấy ma"
--   (ScareService.TrySight), không tính vào MaxPerNight.
-- Chỉ người làm bước đó thấy và nghe (Fx "TaskScare", client Monsters/TaskScareFx dựng cục bộ). Không trừ sanity, không cản task.
-- Mỗi người mỗi cảnh gieo một lần một đêm (Chance), tối đa MaxPerNight cảnh; giữ chỗ bằng ScareService.Hold để không chồng cảnh hù khác.
-- Lệnh debug: /debug taskscare all → bật / tắt luôn gặp mọi cảnh, không giới hạn số lần
--   /debug taskscare taps | bike | flood | speakers | stage | behind | relight → chạy ngay ở node gần nhất
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local TaskScareService = {}

local NODE_TAG = "TaskNode"

-- Cảnh chạy lúc bắt đầu mini game: MauTask → loại mini game → cảnh
local ON_MINIGAME: { [string]: { [string]: string } } = {
	CatHoSo = { MG7 = "Shelf", MG8 = "Knock" },
	DongKhoi = { MG8 = "Knock" },
}
-- Cảnh chạy lúc node xong: MauTask → bước → cảnh
local ON_DONE: { [string]: { [number]: string } } = {
	KhoaVoi = { [1] = "Taps" },
	ThuChiaXe = { [1] = "Bike" },
	TatDenPha = { [2] = "Flood" },
	TatLoa = { [4] = "Speakers", [5] = "Stage" },
	CatHoSo = { [3] = "Behind" },
	SoatHoSo = { [3] = "Behind" },
	KiemKe = { [4] = "Behind" },
	DonLop = { [2] = "Behind", [3] = "Relight" },
	-- Công tắc quạt, cầu dao tầng 2. Cầu dao đèn pha và tủ điện phòng loa đã có cảnh riêng (Flood, Speakers)
	TatQuat = { [1] = "Relight" },
	DonPhong = { [1] = "Relight", [3] = "Relight" },
}

type Track = { rolled: { [string]: boolean }, count: number, whispering: boolean, knocking: boolean, force: boolean, shelfNode: Instance? }

local services: { [string]: any } = {}
local tracks: { [Player]: Track } = {}
local workers: { [Instance]: Player } = {} -- node → người bắt đầu làm gần nhất (mỗi node một lúc chỉ một người)
local rng = Random.new()

local function trackOf(p: Player): Track
	local t = tracks[p]
	if t == nil then
		t = { rolled = {}, count = 0, whispering = false, knocking = false, force = false, shelfNode = nil }
		tracks[p] = t
	end
	return t
end

local function nodes(): { Instance }
	local list = {}
	for _, node in CollectionService:GetTagged(NODE_TAG) do
		if node:IsDescendantOf(workspace) then
			table.insert(list, node)
		end
	end
	return list
end

local function nodeOf(id: any): Instance?
	if type(id) ~= "string" or id == "" then
		return nil
	end
	for _, node in nodes() do
		if node:GetAttribute("InteractId") == id then
			return node
		end
	end
	return nil
end

local function fire(p: Player, kind: string, node: Instance)
	Net.FireClient("Fx", p, "TaskScare", kind, node)
	print(`[TaskScareService] {p.Name}: {kind} ở {node.Name}`)
end

-- Gieo rồi chạy cảnh. Trả về true khi cảnh chạy
local function try(p: Player, kind: string, node: Instance): boolean
	local c = Config.TaskScare
	local t = trackOf(p)
	if not c.Enabled or (not t.force and not c.Nights[services.NightDirector.Night()]) then
		return false
	end
	if not t.force then
		if t.rolled[kind] or t.count >= c.MaxPerNight then
			return false
		end
		if rng:NextNumber() >= c.Chance then
			t.rolled[kind] = true
			return false
		end
	end
	if not services.ScareService.Hold(p, c.HoldSeconds[kind]) then
		return false -- đang bị dí hoặc đang có cảnh hù khác: chưa tính là đã gieo
	end
	t.rolled[kind] = true
	t.count += 1
	fire(p, kind, node)
	return true
end

-- Behind, Relight: cảnh chỉ thấy ma sau khi xong node
local function trySight(p: Player, kind: string, node: Instance)
	local c = Config.TaskScare
	local t = trackOf(p)
	if not c.Enabled or not node:IsA("BasePart") or (t.rolled[kind] and not t.force) then
		return
	end
	if kind == "Behind" then
		-- Cảnh khác đang diễn ra ở đúng chỗ này: cửa sập của Shelf, chữ tự hiện trên bảng của BoardScareService
		local board = Config.BoardScare
		if t.shelfNode == node or (node:GetAttribute("MauTask") == "DonLop" and board.Enabled and board.Nights[services.NightDirector.Night()]) then
			return
		end
	end
	if not t.force and rng:NextNumber() >= c.Chances[kind] then
		return
	end
	if services.ScareService.TrySight(p, kind, c.HoldSeconds[kind], node.Position, t.force) then
		t.rolled[kind] = true
		fire(p, kind, node)
	end
end

local function onMinigame(p: Player)
	local node = nodeOf(p:GetAttribute("InteractId"))
	local scenes = node and ON_MINIGAME[node:GetAttribute("MauTask") :: any]
	local kind = scenes and scenes[p:GetAttribute("InteractMinigame") :: any]
	if node and kind then
		if try(p, kind, node) then
			if kind == "Knock" then
				trackOf(p).knocking = true
			elseif kind == "Shelf" then
				trackOf(p).shelfNode = node
			end
		end
	end
end

-- Mọi node được bốc của nhóm đã xong chưa (Khoá vòi: chờ vòi cuối)
local function groupDone(node: Instance): boolean
	for _, other in nodes() do
		if other:GetAttribute("Nhom") == node:GetAttribute("Nhom")
			and other:GetAttribute("Step") == node:GetAttribute("Step")
			and other:GetAttribute("Active") == true
			and other:GetAttribute("Done") ~= true then
			return false
		end
	end
	return true
end

local function onDone(node: Instance, kind: string)
	if node:GetAttribute("Done") ~= true then
		return
	end
	local p = workers[node]
	workers[node] = nil
	if p == nil or p.Parent == nil then
		return -- xong bằng lệnh debug
	end
	local t = trackOf(p)
	if kind == "Behind" or kind == "Relight" then
		trySight(p, kind, node)
	elseif kind == "Taps" and not groupDone(node) then
		return
	elseif kind == "Speakers" then
		t.whispering = try(p, kind, node)
	elseif kind == "Stage" then
		-- Nửa sau của cảnh loa: không gieo lại, không tính thêm vào MaxPerNight
		if t.whispering and services.ScareService.Hold(p, Config.TaskScare.HoldSeconds.Stage) then
			fire(p, kind, node)
		end
		t.whispering = false
	else
		try(p, kind, node)
	end
end

local function watchPlayer(p: Player)
	p:GetAttributeChangedSignal("InteractId"):Connect(function()
		local node = nodeOf(p:GetAttribute("InteractId"))
		if node then
			workers[node] = p
		end
	end)
	p:GetAttributeChangedSignal("InteractMinigame"):Connect(function()
		-- Thôi bẻ khoá thì cảnh gõ cửa hết: trả chỗ, để cửa vừa mở có thể hù kiểu mở cửa (ScareService)
		local t = trackOf(p)
		if t.knocking and p:GetAttribute("InteractMinigame") ~= "MG8" then
			t.knocking = false
			services.ScareService.Release(p)
		end
		onMinigame(p)
	end)
end

local function debugCommand(p: Player, action: string?)
	if action == "all" then
		local t = trackOf(p)
		t.force = not t.force
		print(`[Debug] {p.Name}: luôn gặp mọi cảnh task = {t.force}`)
		return
	end
	local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	local best: Instance? = nil
	local bestKind = ""
	local bestDistance = math.huge
	for _, node in nodes() do
		local steps = ON_DONE[node:GetAttribute("MauTask") :: any]
		local kind = steps and steps[node:GetAttribute("Step") :: any]
		if kind and string.lower(kind) == action and node:IsA("BasePart") and root and root:IsA("BasePart") then
			local distance = (node.Position - root.Position).Magnitude
			if distance < bestDistance then
				best, bestKind, bestDistance = node, kind, distance
			end
		end
	end
	if best == nil then
		error("Dùng: all | taps | bike | flood | speakers | stage | behind | relight (shelf và knock: bật all rồi chơi mini game)")
	end
	fire(p, bestKind, best)
end

function TaskScareService.Init(s: { [string]: any })
	services = s
end

function TaskScareService.Start()
	for _, node in nodes() do
		local steps = ON_DONE[node:GetAttribute("MauTask") :: any]
		local kind = steps and steps[node:GetAttribute("Step") :: any]
		if kind then
			node:GetAttributeChangedSignal("Done"):Connect(function()
				onDone(node, kind)
			end)
		end
	end
	Players.PlayerAdded:Connect(watchPlayer)
	for _, p in Players:GetPlayers() do
		watchPlayer(p)
	end
	Players.PlayerRemoving:Connect(function(p: Player)
		tracks[p] = nil
		for node, worker in workers do
			if worker == p then
				workers[node] = nil
			end
		end
	end)
	services.NightDirector.Ended:Connect(function()
		table.clear(tracks)
	end)
	services.DebugService.Register("taskscare", debugCommand)
end

return TaskScareService
