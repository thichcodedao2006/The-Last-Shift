--!strict
-- Ô lên xe ở lobby (Workspace/Lobby/KhuDem/Dem1..3/O_*). Mỗi ô có attribute Dem và SoNguoi.
-- Đủ SoNguoi người thì đếm ngược COUNTDOWN_SECONDS rồi teleport cả nhóm vào một server riêng của place Map.
-- Có người bước ra trong lúc đếm thì hủy đếm. Đêm chưa mở (PlayerData.UnlockedNight) thì không cho lên.
-- Teleport data gửi đúng dạng NightDirector bên Map đọc: { Night, Players }.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Net = require(ReplicatedStorage.Shared.Net)
local Places = require(ReplicatedStorage.Shared.Places)
local PlayerData = require(ReplicatedStorage.Shared.PlayerData)

local COUNTDOWN_SECONDS = 20
local POLL_SECONDS = 0.2
local PAD_HEIGHT = 10 -- tính là đứng trên ô nếu cao hơn mặt ô không quá bấy nhiêu stud
local PUSH_OUT_DISTANCE = 4 -- bị từ chối thì đẩy ra sau ô bấy nhiêu stud
local NOTICE_COOLDOWN_SECONDS = 3
local TELEPORT_ATTEMPTS = 3
local PAD_COOLDOWN_SECONDS = 3 -- xe vừa đi thì ô nghỉ bấy nhiêu giây

type Pad = {
	part: BasePart,
	night: number,
	capacity: number,
	members: { Player },
	countdownEndsAt: number?,
	launching: boolean,
	labels: { [string]: TextLabel },
}

local PadService = {}

local pads: { Pad } = {}
local padOf: { [Player]: Pad } = {}
local teleporting: { [Player]: boolean } = {}
local lastNotice: { [Player]: number } = {}

local function notice(p: Player, text: string, force: boolean?)
	local now = os.clock()
	if not force and (lastNotice[p] or -math.huge) + NOTICE_COOLDOWN_SECONDS > now then
		return
	end
	lastNotice[p] = now
	Net.FireClient("LobbyNotice", p, text)
end

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function isInside(pad: Pad, position: Vector3): boolean
	local lp = pad.part.CFrame:PointToObjectSpace(position)
	local half = pad.part.Size / 2
	return math.abs(lp.X) <= half.X and math.abs(lp.Z) <= half.Z and lp.Y >= -1 and lp.Y <= PAD_HEIGHT
end

-- Đẩy ra phía sau ô (ngược hướng bảng), quay mặt về phía ô
local function pushOut(p: Player, pad: Pad)
	local character = p.Character
	if character then
		local back = pad.part.Size.Z / 2 + PUSH_OUT_DISTANCE
		character:PivotTo(pad.part.CFrame * CFrame.new(0, 3, back))
	end
end

-- Bảng ---------------------------------------------------------------------------

local function findLabels(part: BasePart): { [string]: TextLabel }
	local labels: { [string]: TextLabel } = {}
	local board = part:FindFirstChild("BangO")
	if board then
		for _, d in board:GetDescendants() do
			if d:IsA("TextLabel") then
				labels[d.Name] = d
			end
		end
	end
	return labels
end

local function setLabel(pad: Pad, name: string, text: string)
	local label = pad.labels[name]
	if label and label.Text ~= text then
		label.Text = text
	end
end

local function refreshBoard(pad: Pad)
	setLabel(pad, "SoNguoi", `{#pad.members}/{pad.capacity}`)
	local endsAt = pad.countdownEndsAt
	if pad.launching then
		setLabel(pad, "DemNguoc", "0")
	elseif endsAt then
		setLabel(pad, "DemNguoc", tostring(math.max(0, math.ceil(endsAt - os.clock()))))
	else
		setLabel(pad, "DemNguoc", tostring(COUNTDOWN_SECONDS))
	end
end

local function collectPads()
	local lobby = workspace:FindFirstChild("Lobby")
	local area = lobby and lobby:FindFirstChild("KhuDem")
	if area == nil then
		warn("[PadService] Không tìm thấy Workspace/Lobby/KhuDem")
		return
	end
	for _, d in area:GetDescendants() do
		local night = d:GetAttribute("Dem")
		local capacity = d:GetAttribute("SoNguoi")
		if d:IsA("BasePart") and typeof(night) == "number" and typeof(capacity) == "number" then
			local pad: Pad = {
				part = d,
				night = night,
				capacity = capacity,
				members = {},
				countdownEndsAt = nil,
				launching = false,
				labels = findLabels(d),
			}
			table.insert(pads, pad)
			refreshBoard(pad)
		end
	end
	print(`[PadService] {#pads} ô lên xe`)
end

-- Lên xe -------------------------------------------------------------------------

local function tryJoin(p: Player, pad: Pad)
	local data = PlayerData.Get(p)
	if data == nil then
		notice(p, "Đang tải dữ liệu của bạn, thử lại sau vài giây.")
		pushOut(p, pad)
	elseif data.UnlockedNight < pad.night then
		notice(p, `Bạn chưa mở Đêm {pad.night}. Hãy thắng Đêm {pad.night - 1} trước.`)
		pushOut(p, pad)
	elseif pad.launching then
		notice(p, "Xe vừa xuất phát, chờ chuyến sau nhé.")
		pushOut(p, pad)
	elseif #pad.members >= pad.capacity then
		notice(p, "Xe này đã đủ người, bạn chọn xe khác nhé.")
		pushOut(p, pad)
	else
		table.insert(pad.members, p)
		padOf[p] = pad
	end
end

-- Nhả khóa dữ liệu rồi teleport. Trả về true nếu Roblox đã nhận lệnh teleport
local function teleportGroup(group: { Player }, night: number): (boolean, string?)
	for _, p in group do
		PlayerData.Release(p) -- server Map mới tải được dữ liệu
	end
	local lastError = "?"
	for attempt = 1, TELEPORT_ATTEMPTS do
		local present = {}
		for _, p in group do
			if p.Parent ~= nil then
				table.insert(present, p)
			end
		end
		if #present == 0 then
			return true
		end
		local ok, err = pcall(function()
			local options = Instance.new("TeleportOptions")
			options.ReservedServerAccessCode = TeleportService:ReserveServer(Places.Map)
			options:SetTeleportData({ Night = night, Players = #present })
			TeleportService:TeleportAsync(Places.Map, present, options)
		end)
		if ok then
			return true
		end
		lastError = tostring(err)
		warn(`[PadService] Teleport lỗi ({attempt}/{TELEPORT_ATTEMPTS}): {lastError}`)
		task.wait(attempt * 2)
	end
	return false, lastError
end

local function launch(pad: Pad)
	pad.launching = true -- đặt trước lần yield đầu tiên để poll không gọi launch lần nữa
	local group = table.clone(pad.members)
	for _, p in group do
		teleporting[p] = true
	end
	refreshBoard(pad)

	if RunService:IsStudio() then
		-- Studio không teleport được: chỉ báo rồi mở lại ô để test tiếp
		print(`[PadService] Studio: giả lập xuất phát Đêm {pad.night}, {#group} người`)
		for _, p in group do
			teleporting[p] = nil
			notice(p, `(Studio) Xe Đêm {pad.night} xuất phát. Bản thật sẽ teleport sang map.`, true)
		end
	else
		local ok, err = teleportGroup(group, pad.night)
		if not ok then
			warn(`[PadService] Không teleport được nhóm Đêm {pad.night}: {err}`)
			for _, p in group do
				teleporting[p] = nil
				if p.Parent ~= nil then
					task.spawn(PlayerData.Load, p) -- giành lại khóa đã nhả trước khi teleport
					notice(p, "Không chuyển được sang map. Bạn lên xe lại giúp nhé.", true)
				end
			end
		end
	end

	for _, p in group do
		if padOf[p] == pad then
			padOf[p] = nil
		end
	end
	table.clear(pad.members)
	pad.countdownEndsAt = nil
	task.wait(PAD_COOLDOWN_SECONDS)
	pad.launching = false
	refreshBoard(pad)
end

local function poll()
	-- 1) Bỏ người đã bước ra, rời game hoặc mất nhân vật
	for _, pad in pads do
		if pad.launching then
			continue
		end
		for i = #pad.members, 1, -1 do
			local p = pad.members[i]
			local root = rootOf(p)
			if p.Parent == nil or root == nil or not isInside(pad, root.Position) then
				table.remove(pad.members, i)
				padOf[p] = nil
			end
		end
	end

	-- 2) Người mới bước vào ô
	for _, p in Players:GetPlayers() do
		if padOf[p] or teleporting[p] then
			continue
		end
		local root = rootOf(p)
		if root == nil then
			continue
		end
		for _, pad in pads do
			if isInside(pad, root.Position) then
				tryJoin(p, pad)
				break
			end
		end
	end

	-- 3) Đủ người thì đếm ngược, thiếu người thì hủy đếm
	for _, pad in pads do
		if not pad.launching then
			if #pad.members >= pad.capacity then
				if pad.countdownEndsAt == nil then
					pad.countdownEndsAt = os.clock() + COUNTDOWN_SECONDS
				elseif os.clock() >= (pad.countdownEndsAt :: number) then
					task.spawn(launch, pad)
				end
			else
				pad.countdownEndsAt = nil
			end
		end
		refreshBoard(pad)
	end
end

function PadService.Start()
	collectPads()

	Players.PlayerRemoving:Connect(function(p: Player)
		padOf[p] = nil
		teleporting[p] = nil
		lastNotice[p] = nil
	end)

	-- Roblox đã nhận lệnh nhưng teleport của một người hỏng giữa chừng: cho người đó ở lại lobby
	TeleportService.TeleportInitFailed:Connect(function(p: Player, result: Enum.TeleportResult, message: string)
		if not teleporting[p] then
			return
		end
		teleporting[p] = nil
		warn(`[PadService] Teleport của {p.Name} thất bại: {result.Name} {message}`)
		task.spawn(PlayerData.Load, p)
		notice(p, "Chuyển sang map thất bại. Bạn lên xe lại giúp nhé.", true)
	end)

	while true do
		poll()
		task.wait(POLL_SECONDS)
	end
end

return PadService