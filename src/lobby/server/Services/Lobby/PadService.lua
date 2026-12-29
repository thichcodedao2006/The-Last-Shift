--!strict
-- Ô lên xe ở lobby (Workspace/Lobby/KhuDem/Dem1..3/O_*). Mỗi ô có attribute Dem và SoNguoi.
-- Đủ SoNguoi người thì đếm ngược COUNTDOWN_SECONDS rồi mở phòng chọn nhân vật (openRoom). Người lên ô đầu tiên là
-- chủ phòng; mỗi nhân vật một người. Mọi người khác sẵn sàng thì chủ phòng bấm Start, cả nhóm mới teleport sang
-- place của đêm (NIGHT_PLACE). Trong phòng nhân vật bị neo; có người rời thì phòng đi tiếp với số còn lại.
-- Có người bước ra trong lúc đếm thì hủy đếm. Đêm chưa mở (PlayerData.UnlockedNight) thì không cho lên.
-- Teleport data gửi đúng dạng NightDirector bên Map đọc: { Night, Players, Roles }, Roles là [UserId dạng chuỗi] = mã role (RoleService đọc).
-- Quick Join (Remote QuickJoin: night, size): người chơi chọn đêm và số người (size 0 = nhanh nhất), server chọn ô
-- đúng cỡ đông người nhất rồi đưa nhân vật lên ô; phần còn lại do poll lo như đi bộ vào.
-- Mỗi ô có attribute Members (số người đang đứng) và Launching để bảng Quick Join phía client hiện số người chờ.
-- Người đang đứng trên ô có attribute PadNight, PadCount, PadCapacity, PadDepartAt (giờ server) để HUD vẽ bảng chờ.
-- Người trong phòng chọn có thêm PadRoom (số thứ tự ô), PadHost, PadReady và Role để RoomController vẽ bảng chọn.
-- PadDeparting = true từ lúc chủ phòng bấm Start: client giữ màn đen + loading cho tới khi sang place đêm.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Net = require(ReplicatedStorage.Shared.Net)
local Places = require(ReplicatedStorage.Shared.Places)
local PlayerData = require(ReplicatedStorage.Shared.PlayerData)
local RoleDefs = require(ReplicatedStorage.Shared.Defs.RoleDefs)

local COUNTDOWN_SECONDS = 3 -- đủ người thì 3 giây là đi
local POLL_SECONDS = 0.2
local PAD_HEIGHT = 10 -- tính là đứng trên ô nếu cao hơn mặt ô không quá bấy nhiêu stud
local PUSH_OUT_DISTANCE = 4 -- bị từ chối thì đẩy ra sau ô bấy nhiêu stud
local NOTICE_COOLDOWN_SECONDS = 3
local TELEPORT_ATTEMPTS = 3
local PAD_COOLDOWN_SECONDS = 3 -- xe vừa đi thì ô nghỉ bấy nhiêu giây
local MAX_OPEN_NIGHT = 2 -- Đêm 3 đang làm: ô Đêm 3 báo Coming soon, kể cả người đã mở
local FREE_NIGHT = 2 -- (Tiến 30/12) tới đêm này ai cũng lên xe được, chưa thắng đêm trước cũng đi; khớp với NoticeController. 1: khoá như cũ
local QUICK_JOIN_SPREAD = 2.5 -- Quick Join đặt người cách nhau bấy nhiêu stud trên ô, tránh chồng lên nhau
local BOARD_IDLE = Color3.fromRGB(255, 204, 0) -- dòng giữa bảng (WAITING) màu vàng, cùng vàng với HUD
local BOARD_ACTIVE = Color3.fromRGB(255, 204, 0) -- dòng giữa khi đếm ngược / GO!: cũng vàng
-- Place đêm mà xe đi tới (21/12: Đêm 2 sang "Bản demo 02"). Place cùng universe lobby thì ReserveServer cho nhóm;
-- place universe khác (demo) không giữ được server riêng nên cả nhóm vào server public. Cần bật
-- Game Settings > Security > Allow Third Party Teleports ở lobby (và ở demo để về lobby).
local NIGHT_PLACE: { [number]: number } = {
	[1] = Places.Map,
	[2] = Places.Map_Night2, -- 21/12: demo_02 publish đè vào Map_Night2 (cùng universe lobby)
}
local SAME_UNIVERSE: { [number]: boolean } = {
	[Places.Map] = true,
	[Places.Map_Night2] = true,
}

type Pad = {
	part: BasePart,
	night: number,
	capacity: number,
	members: { Player },
	countdownEndsAt: number?,
	departAt: number?, -- cùng thời điểm với countdownEndsAt nhưng theo workspace:GetServerTimeNow() để client tự đếm
	launching: boolean,
	picking: boolean, -- đang mở phòng chọn nhân vật
	labels: { [string]: TextLabel },
	car: number, -- số xe in trên bảng (attribute CarNumber của ô)
	zone: BasePart?, -- part con tên VungSang: ẩn khi ô trống, hiện khi có người đứng để người khác thấy
	zoneTransparency: number,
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

-- Attribute cho HUD: ghi khi đứng trên ô, xoá khi rời ô
local function setPadAttributes(p: Player, pad: Pad?)
	if pad then
		p:SetAttribute("PadNight", pad.night)
		p:SetAttribute("PadCount", #pad.members)
		p:SetAttribute("PadCapacity", pad.capacity)
		p:SetAttribute("PadDepartAt", pad.departAt)
		if pad.picking or pad.launching then
			p:SetAttribute("PadRoom", table.find(pads, pad))
			p:SetAttribute("PadHost", pad.members[1] == p)
			p:SetAttribute("PadDeparting", pad.launching or nil)
		end
	else
		p:SetAttribute("PadNight", nil)
		p:SetAttribute("PadCount", nil)
		p:SetAttribute("PadCapacity", nil)
		p:SetAttribute("PadDepartAt", nil)
		p:SetAttribute("PadRoom", nil)
		p:SetAttribute("PadHost", nil)
		p:SetAttribute("PadReady", nil)
		p:SetAttribute("PadDeparting", nil)
		p:SetAttribute("Role", nil)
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

local function setLabel(pad: Pad, name: string, text: string, color: Color3?)
	local label = pad.labels[name]
	if label then
		if label.Text ~= text then
			label.Text = text
		end
		if color and label.TextColor3 ~= color then
			label.TextColor3 = color
		end
	end
end

local function refreshZone(pad: Pad)
	local zone = pad.zone
	if zone then
		local target = if #pad.members > 0 then pad.zoneTransparency else 1
		if zone.Transparency ~= target then
			zone.Transparency = target
		end
	end
end

-- Bảng ô 3 dòng (nhãn Ten, DemNguoc, TrangThai trong BangO):
--   chưa đủ người   CAR 4 - 1/4 PLAYERS / WAITING (kem) / NEED 3 MORE
--   đang đếm ngược  CAR 4 - 4/4 PLAYERS / 10, 9, 8... (cam) / STARTING
--   đang chọn role  CAR 4 - 4/4 PLAYERS / PICKING / CHARACTERS
--   xe vừa chạy     CAR 4 - 0/4 PLAYERS / GO! (cam) / (trống)
local function refreshBoard(pad: Pad)
	refreshZone(pad)
	pad.part:SetAttribute("Members", #pad.members)
	pad.part:SetAttribute("Launching", pad.launching or pad.picking)
	local unit = if pad.capacity == 1 then "PLAYER" else "PLAYERS"
	setLabel(pad, "Ten", `CAR {pad.car} - {#pad.members}/{pad.capacity} {unit}`)
	local endsAt = pad.countdownEndsAt
	if pad.launching then
		setLabel(pad, "DemNguoc", "GO!", BOARD_ACTIVE)
		setLabel(pad, "TrangThai", "")
	elseif pad.picking then
		setLabel(pad, "DemNguoc", "PICKING", BOARD_ACTIVE)
		setLabel(pad, "TrangThai", "CHARACTERS")
	elseif endsAt then
		local seconds = math.max(0, math.ceil(endsAt - os.clock()))
		setLabel(pad, "DemNguoc", tostring(seconds), BOARD_ACTIVE)
		setLabel(pad, "TrangThai", "STARTING")
	else
		setLabel(pad, "DemNguoc", "WAITING", BOARD_IDLE)
		setLabel(pad, "TrangThai", `NEED {pad.capacity - #pad.members} MORE`)
	end
	for _, p in pad.members do
		setPadAttributes(p, pad)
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
				departAt = nil,
				launching = false,
				picking = false,
				labels = findLabels(d),
				car = 0,
				zone = nil,
				zoneTransparency = 0,
			}
			-- Số xe: attribute CarNumber (TranslatePadBoards đặt); thiếu thì lấy số trong chữ cũ của bảng, rồi tới sức chứa
			local car = d:GetAttribute("CarNumber")
			local title = pad.labels.Ten
			pad.car = if typeof(car) == "number"
				then car
				else tonumber(title and string.match(title.Text, "(%d+)")) or capacity
			local zone = d:FindFirstChild("VungSang")
			if zone and zone:IsA("BasePart") then
				pad.zone = zone
				pad.zoneTransparency = zone.Transparency
				zone.Transparency = 1 -- ẩn cho tới khi có người đứng vào
			end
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
		notice(p, "Loading your data, try again in a few seconds.")
		pushOut(p, pad)
	elseif pad.night > MAX_OPEN_NIGHT or math.max(data.UnlockedNight, FREE_NIGHT) < pad.night then
		-- Tường Blocker đã chặn ở phía client; lọt vào được (lag, hack) thì chỉ không nhận lên xe, không đẩy ra
		return
	elseif pad.picking then
		notice(p, "This group is getting ready. Pick another bus.")
		pushOut(p, pad)
	elseif pad.launching then
		notice(p, "This bus just left. Wait for the next one.")
		pushOut(p, pad)
	elseif #pad.members >= pad.capacity then
		notice(p, "This bus is full. Pick another one.")
		pushOut(p, pad)
	else
		table.insert(pad.members, p)
		padOf[p] = pad
		setPadAttributes(p, pad)
	end
end

-- Nhả khóa dữ liệu rồi teleport. Trả về true nếu Roblox đã nhận lệnh teleport
local function teleportGroup(group: { Player }, night: number): (boolean, string?)
	for _, p in group do
		PlayerData.Release(p) -- server Map mới tải được dữ liệu
	end
	local roles = {}
	for _, p in group do
		roles[tostring(p.UserId)] = p:GetAttribute("Role")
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
			local placeId = NIGHT_PLACE[night] or Places.Map
			local options = Instance.new("TeleportOptions")
			if SAME_UNIVERSE[placeId] then
				options.ReservedServerAccessCode = TeleportService:ReserveServer(placeId)
			end
			options:SetTeleportData({ Night = night, Players = #present, Roles = roles })
			TeleportService:TeleportAsync(placeId, present, options)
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

-- Phòng chọn nhân vật ------------------------------------------------------------

local function setAnchored(p: Player, anchored: boolean)
	local root = rootOf(p)
	if root then
		root.Anchored = anchored
	end
end

local function openRoom(pad: Pad)
	pad.picking = true
	pad.countdownEndsAt = nil
	pad.departAt = nil
	for _, p in pad.members do
		setAnchored(p, true) -- phím di chuyển không làm rơi khỏi ô lúc đang xem bảng
	end
end

-- Chủ phòng phải có nhân vật; người khác phải có nhân vật và đã sẵn sàng
local function canStart(pad: Pad): boolean
	for i, p in pad.members do
		if p:GetAttribute("Role") == nil or (i > 1 and p:GetAttribute("PadReady") ~= true) then
			return false
		end
	end
	return #pad.members > 0
end

local function pickRole(p: Player, role: string)
	local pad = padOf[p]
	if pad == nil or not pad.picking or RoleDefs[role] == nil then
		return
	end
	if pad.members[1] ~= p and p:GetAttribute("PadReady") then
		return -- đã sẵn sàng thì bỏ sẵn sàng rồi mới đổi
	end
	for _, other in pad.members do
		if other ~= p and other:GetAttribute("Role") == role then
			return
		end
	end
	p:SetAttribute("Role", role)
end

local function launch(pad: Pad)
	pad.launching = true -- đặt trước lần yield đầu tiên để Start không gọi launch lần nữa
	pad.picking = false
	local group = table.clone(pad.members)
	for _, p in group do
		teleporting[p] = true
	end
	refreshBoard(pad)

	if RunService:IsStudio() then
		-- Studio không teleport được: chỉ báo rồi mở lại ô để test tiếp
		print(`[PadService] Studio: giả lập xuất phát Đêm {pad.night}, {#group} người`)
		task.wait(2) -- đủ lâu để xem màn loading
		for _, p in group do
			teleporting[p] = nil
			notice(p, `(Studio) Night {pad.night} bus departed. The live game teleports to the map here.`, true)
		end
	else
		local ok, err = teleportGroup(group, pad.night)
		if not ok then
			warn(`[PadService] Không teleport được nhóm Đêm {pad.night}: {err}`)
			for _, p in group do
				teleporting[p] = nil
				if p.Parent ~= nil then
					task.spawn(PlayerData.Load, p) -- giành lại khóa đã nhả trước khi teleport
					notice(p, "Couldn't reach the map. Please board again.", true)
				end
			end
		end
	end

	for _, p in group do
		if padOf[p] == pad then
			padOf[p] = nil
		end
		-- Teleport đã nhận lệnh thì giữ nguyên (màn đen) tới khi rời server; hỏng thì TeleportInitFailed dọn
		if p.Parent ~= nil and not teleporting[p] then
			setPadAttributes(p, nil)
			setAnchored(p, false)
		end
	end
	table.clear(pad.members)
	pad.countdownEndsAt = nil
	pad.departAt = nil
	task.wait(PAD_COOLDOWN_SECONDS)
	pad.launching = false
	refreshBoard(pad)
end

local function roomAction(p: Player, action: string)
	local pad = padOf[p]
	if pad == nil or not pad.picking then
		return
	end
	if action == "Ready" then
		if p:GetAttribute("Role") ~= nil then
			p:SetAttribute("PadReady", true)
		end
	elseif action == "Unready" then
		p:SetAttribute("PadReady", nil)
	elseif action == "Start" then
		if pad.members[1] == p and canStart(pad) then
			launch(pad)
		end
	elseif action == "Leave" then
		table.remove(pad.members, table.find(pad.members, p)) -- người kế tiếp thành chủ phòng
		padOf[p] = nil
		setPadAttributes(p, nil)
		setAnchored(p, false)
		pushOut(p, pad)
	end
end

-- Quick Join ---------------------------------------------------------------------

-- size 1..4: ô đúng sức chứa đó, chưa đầy, không đang chạy; nhiều ô cùng cỡ (4 người A, B) thì chọn ô đông hơn.
-- size 0 (FASTEST): ô có người chờ mà còn ít chỗ trống nhất; chưa ai chờ thì ô lớn nhất. Bỏ ô 1 người.
local function pickPad(night: number, size: number): Pad?
	local best: Pad? = nil
	local bestKey = -math.huge
	for _, pad in pads do
		if pad.night ~= night or pad.launching or pad.picking or #pad.members >= pad.capacity then
			continue
		end
		local key
		if size == 0 then
			if pad.capacity <= 1 then
				continue
			end
			key = if #pad.members > 0 then 1000 - (pad.capacity - #pad.members) else pad.capacity
		elseif pad.capacity == size then
			key = #pad.members
		else
			continue
		end
		if key > bestKey then
			best = pad
			bestKey = key
		end
	end
	return best
end

local function quickJoin(p: Player, night: number, size: number)
	if padOf[p] or teleporting[p] then
		return
	end
	-- Client gửi số tuỳ ý được: chỉ nhận số nguyên trong khoảng hợp lệ
	if night ~= math.floor(night) or size ~= math.floor(size) or size < 0 or size > 4 then
		return
	end
	local data = PlayerData.Get(p)
	if data == nil then
		notice(p, "Loading your data, try again in a few seconds.", true)
		return
	end
	if night < 1 or night > MAX_OPEN_NIGHT or night > math.max(data.UnlockedNight, FREE_NIGHT) then
		return
	end
	local character = p.Character
	if character == nil or rootOf(p) == nil then
		return
	end
	local pad = pickPad(night, size)
	if pad == nil then
		local what = if size == 0 then "buses" elseif size == 1 then "solo buses" else `{size}-player buses`
		notice(p, `All Night {night} {what} are full. Try another option.`, true)
		return
	end
	-- Đặt lệch theo số người đã đứng để không chồng lên nhau; poll sẽ nhận vào ô ở lượt kế
	local slot = #pad.members
	local half = math.max(0, pad.part.Size.X / 2 - 1.5)
	local offsetX = math.clamp((slot % 4 - 1.5) * QUICK_JOIN_SPREAD, -half, half)
	character:PivotTo(pad.part.CFrame * CFrame.new(offsetX, 3, 0))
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
			-- Trong phòng chọn chỉ bỏ người đã rời game; chết hay hồi sinh vẫn giữ chỗ
			if p.Parent == nil or (not pad.picking and (root == nil or not isInside(pad, root.Position))) then
				table.remove(pad.members, i)
				padOf[p] = nil
				if p.Parent ~= nil then
					setPadAttributes(p, nil)
				end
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

	-- 3) Đủ người thì đếm ngược rồi mở phòng chọn, thiếu người thì hủy đếm
	for _, pad in pads do
		if pad.picking then
			pad.picking = #pad.members > 0 -- mọi người rời hết thì đóng phòng
		elseif not pad.launching then
			if #pad.members >= pad.capacity then
				if pad.countdownEndsAt == nil then
					pad.countdownEndsAt = os.clock() + COUNTDOWN_SECONDS
					pad.departAt = workspace:GetServerTimeNow() + COUNTDOWN_SECONDS
				elseif os.clock() >= (pad.countdownEndsAt :: number) then
					openRoom(pad)
				end
			else
				pad.countdownEndsAt = nil
				pad.departAt = nil
			end
		end
		refreshBoard(pad)
	end
end

function PadService.Start()
	collectPads()

	Net.OnServer("QuickJoin", quickJoin)
	Net.OnServer("PickRole", pickRole)
	Net.OnServer("RoomAction", roomAction)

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
		setPadAttributes(p, nil)
		setAnchored(p, false)
		warn(`[PadService] Teleport của {p.Name} thất bại: {result.Name} {message}`)
		task.spawn(PlayerData.Load, p)
		notice(p, "Teleport to the map failed. Please board again.", true)
	end)

	while true do
		poll()
		task.wait(POLL_SECONDS)
	end
end

return PadService