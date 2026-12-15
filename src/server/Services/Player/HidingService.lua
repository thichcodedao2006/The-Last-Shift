--!strict
-- Luật đi trốn: giữ E để vào/ra chỗ trốn có tag HidingSpot (Kind: Locker, Bed, Toilet).
--   - Vào chỗ trốn: State = Hiding ngay (chặn task, đồ, chạy).
--   - Vào là tính là trốn ngay (IsHidden = true, Changed true), không chờ cửa đóng (Thành 15/12).
--     Chỗ trốn có cửa (con tên Door1/Door2: tủ, buồng vệ sinh): cửa mở lúc vào rồi tự đóng sau
--     LockerCloseDelay, chỉ là hình ảnh.
--   - Không có cửa (giường): tính là trốn ngay khi vào.
--   - Cửa tủ: đóng khi không có ai. Cửa buồng vệ sinh (Toilet): MỞ khi không có ai,
--     đóng khi có người trốn, mở lại khi ra (map dựng cửa ở thế đóng; game tự mở lúc chạy).
--   - Riêng Locker cho ở tối đa LockerMaxSeconds, hết giờ thì Eject.
--   - Cách Builder dựng chỗ trốn: docs/World Contract.md, mục "Dựng chỗ trốn".
-- Lệnh debug: /debug hide · /debug hide eject · /debug hide max <giây>
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Config = require(ReplicatedStorage.Shared.Config)

export type SpotKind = "Locker" | "Bed" | "Toilet"

-- Loại chỗ trốn để cửa MỞ khi không có ai (các loại khác có cửa thì để đóng)
local DOOR_REST_OPEN: { [string]: boolean } = { Toilet = true }

type Hide = {
	spot: Model,
	kind: SpotKind,
	returnCFrame: CFrame, -- chỗ đứng trước khi vào, để trả về khi ra
	token: number,        -- mỗi lần vào một số mới, để hẹn giờ cũ biết mình lỗi thời
	concealed: boolean,   -- đã thật sự khuất (Locker: cửa đã đóng)
}

type Leaf = { part: PVInstance, hinge: CFrame, sign: number } -- cánh cửa là Part hoặc Model
type Locker = { leaves: { Leaf }, alpha: NumberValue, tween: Tween? }

local HidingService = {}

-- (p, hidden, spot): true khi đã khuất hẳn, false khi rời chỗ trốn sau khi đã khuất
HidingService.Changed = Signal.new() :: Signal.Signal<Player, boolean, Model?>
-- (p, spot, giây còn lại): bấm vào chỗ trốn đang bị khoá (LockSpot), không vào được
HidingService.Blocked = Signal.new() :: Signal.Signal<Player, Model, number>

local services: { [string]: any } = {}
local hiding: { [Player]: Hide? } = {}   -- ai đang ở chỗ trốn nào
local occupant: { [Model]: Player? } = {} -- chỗ nào đang có người
local lockers: { [Model]: Locker } = {}   -- trạng thái cửa của chỗ trốn, tạo khi dùng lần đầu
local lockedUntil: { [Model]: number } = {} -- chỗ trốn bị khoá tới mốc os.clock() này (LockSpot)
local nextToken = 0
local lockerMaxSeconds = Config.Hiding.LockerMaxSeconds -- Config chỉ đọc; /debug hide max đổi biến này

local function rootOf(p: Player): BasePart?
	local char = p.Character
	return char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Giữ nhân vật đứng yên trong chỗ trốn: anchor gốc, và tắt bộ giữ thăng bằng của Humanoid
-- (nằm ngang dưới giường thì Humanoid cứ cố đứng dậy, làm nhân vật và camera giật liên tục)
local function freeze(p: Player, on: boolean)
	local root = rootOf(p)
	if root then
		root.Anchored = on
	end
	local char = p.Character
	local humanoid = char and char:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.PlatformStand = on
		humanoid.AutoRotate = not on
	end
end

local function kindOf(spot: Instance): SpotKind?
	local kind = spot:GetAttribute("Kind")
	if kind == "Locker" or kind == "Bed" or kind == "Toilet" then
		return kind
	end
	warn(`[HidingService] Kind sai ở {spot:GetFullName()}: {tostring(kind)} (cần Locker, Bed hoặc Toilet)`)
	return nil
end


-- Tủ: quay mặt ra cửa (tâm Door1/Door2 so với thân, làm tròn về trục X hoặc Z của PrimaryPart)
local function lockerCFrame(spot: Model, primary: BasePart): CFrame
	local sum, count = Vector3.zero, 0
	for _, name in { "Door1", "Door2" } do
		local door = spot:FindFirstChild(name)
		if door and door:IsA("Model") then
			sum += (door :: Model):GetBoundingBox().Position
			count += 1
		elseif door and door:IsA("BasePart") then
			sum += (door :: BasePart).Position
			count += 1
		end
	end
	if count == 0 then
		return primary.CFrame
	end
	local rel = primary.CFrame:PointToObjectSpace(sum / count)
	local half = primary.Size / 2
	local localDir = if math.abs(rel.X / half.X) >= math.abs(rel.Z / half.Z)
		then Vector3.new(math.sign(rel.X), 0, 0)
		else Vector3.new(0, 0, math.sign(rel.Z))
	local pos = primary.Position
	return CFrame.lookAt(pos, pos + primary.CFrame:VectorToWorldSpace(localDir))
end

-- Cửa chỗ trốn (tủ, buồng vệ sinh)

local function lockerOf(spot: Model): Locker
	local existing = lockers[spot]
	if existing then
		return existing
	end
	local angle = math.rad(Config.Hiding.LockerDoorAngle)
	local bodyPos = (spot.PrimaryPart :: BasePart).Position
	local leaves: { Leaf } = {}
	for _, name in { "Door1", "Door2" } do
		local found = spot:FindFirstChild(name)
		if found and (found:IsA("BasePart") or found:IsA("Model")) then
			local door = found :: PVInstance
			local hinge = door:GetPivot() -- bản lề = pivot Builder đặt ở mép cửa
			local centre = if found:IsA("Model")
				then (found :: Model):GetBoundingBox().Position
				else (found :: BasePart).Position
			local offset = hinge:PointToObjectSpace(centre) -- tâm cửa nhìn từ bản lề
			local function centreAt(sign: number): Vector3
				return (hinge * CFrame.Angles(0, sign * angle, 0)):PointToWorldSpace(offset)
			end
			-- chiều mở ra ngoài: tâm cánh cửa đi xa chỗ nấp (PrimaryPart) hơn
			local sign = if (centreAt(1) - bodyPos).Magnitude >= (centreAt(-1) - bodyPos).Magnitude then 1 else -1
			table.insert(leaves, { part = door, hinge = hinge, sign = sign })
		end
	end
	local alpha = Instance.new("NumberValue") -- 0 = đóng, 1 = mở
	alpha.Changed:Connect(function(a: number)
		for _, leaf in leaves do
			leaf.part:PivotTo(leaf.hinge * CFrame.Angles(0, leaf.sign * angle * a, 0))
		end
	end)
	local locker: Locker = { leaves = leaves, alpha = alpha, tween = nil }
	lockers[spot] = locker
	return locker
end

-- Chỗ trốn có cánh Door1/Door2 không (tủ, buồng vệ sinh)
local function hasDoors(spot: Model): boolean
	return #lockerOf(spot).leaves > 0
end

-- Mở/đóng cửa tủ; `done` chạy khi tới nơi (không chạy nếu bị lệnh khác cắt ngang)
local function animate(spot: Model, open: boolean, done: (() -> ())?)
	local locker = lockerOf(spot)
	if locker.tween then
		locker.tween:Cancel()
		locker.tween = nil
	end
	local target = if open then 1 else 0
	local remaining = math.abs(locker.alpha.Value - target)
	if remaining < 1e-3 then
		if done then
			done()
		end
		return
	end
	local tween = TweenService:Create(locker.alpha,
		TweenInfo.new(Config.Hiding.LockerDoorSeconds * remaining, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Value = target })
	locker.tween = tween
	tween.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed then
			locker.tween = nil
			if done then
				done()
			end
		end
	end)
	tween:Play()
end

-- Trốn / ra

local function conceal(p: Player, token: number)
	local hide = hiding[p]
	if hide and hide.token == token and not hide.concealed then
		hide.concealed = true
		HidingService.Changed:Fire(p, true, hide.spot)
	end
end

-- Dọn dữ liệu và đưa nhân vật ra. Gọi cả khi State bị đổi từ bên ngoài
local function release(p: Player)
	local hide = hiding[p]
	if hide == nil then
		return
	end
	hiding[p] = nil
	occupant[hide.spot] = nil

	freeze(p, false)
	local root = rootOf(p)
	if root then
		root.CFrame = hide.returnCFrame
	end
	if hide.concealed then
		HidingService.Changed:Fire(p, false, hide.spot)
	end

	if hasDoors(hide.spot) then
		local spot = hide.spot
		if DOOR_REST_OPEN[hide.kind] then
			animate(spot, true) -- buồng vệ sinh: mở cho người chơi ra rồi để mở luôn
		else
			animate(spot, true, function()
				task.delay(Config.Hiding.LockerCloseDelay, function()
					if occupant[spot] == nil then -- có người khác vào thì để luồng của họ lo cửa
						animate(spot, false)
					end
				end)
			end)
		end
	end
end

-- Lúc server chạy: mở sẵn cửa của các chỗ trốn để mở khi không có ai (map dựng cửa ở thế đóng)
local function openAtRest(spot: Instance)
	if not spot:IsA("Model") or spot.PrimaryPart == nil or occupant[spot] ~= nil then
		return
	end
	local kind = spot:GetAttribute("Kind")
	if typeof(kind) == "string" and DOOR_REST_OPEN[kind] and hasDoors(spot) then
		lockerOf(spot).alpha.Value = 1 -- mở ngay, không cần hoạt ảnh
	end
end

local function leave(p: Player, reason: string)
	if hiding[p] == nil then
		return
	end
	services.PlayerState.Request(p, "Alive", reason)
	release(p) -- nếu listener PlayerState.Changed đã release rồi thì dòng này không làm gì
end

local function enter(p: Player, spot: Model)
	local kind = kindOf(spot)
	local root = rootOf(p)
	local primary = spot.PrimaryPart
	if kind == nil or root == nil or primary == nil or occupant[spot] ~= nil then
		return
	end
	if not services.PlayerState.Request(p, "Hiding", "hide") then
		return -- ví dụ đang Downed: bảng ALLOWED từ chối
	end

	nextToken += 1
	local token = nextToken
	hiding[p] = { spot = spot, kind = kind :: SpotKind, returnCFrame = root.CFrame, token = token, concealed = false }
	occupant[spot] = p

	root.CFrame = if kind == "Locker" then lockerCFrame(spot, primary) else primary.CFrame
	freeze(p, true)

	if hasDoors(spot) then
		-- mở cửa → chờ một chút → tự đóng (chỉ là hình ảnh, đã khuất từ lúc vào)
		animate(spot, true, function()
			task.delay(Config.Hiding.LockerCloseDelay, function()
				local hide = hiding[p]
				if hide and hide.token == token then
					animate(spot, false)
				end
			end)
		end)
	end
	conceal(p, token) -- bấm E vào là khuất ngay, không chờ cửa đóng (Thành 15/12)

	if kind == "Locker" then
		task.delay(lockerMaxSeconds, function() -- B7.2: chỉ tủ bị giới hạn thời gian
			local hide = hiding[p]
			if hide and hide.token == token then
				leave(p, "locker_timeout")
			end
		end)
	end
end

local function watchCharacter(p: Player)
	p.CharacterRemoving:Connect(function()
		leave(p, "character_removed")
	end)
end

-- API

-- Đã khuất hẳn chưa (Locker: cửa đã đóng). Quái dùng hàm này để bỏ qua người chơi.
function HidingService.IsHidden(p: Player): boolean
	local hide = hiding[p]
	return hide ~= nil and hide.concealed
end

-- Đang ở trong chỗ trốn (kể cả lúc cửa tủ còn hở)
function HidingService.IsInSpot(p: Player): boolean
	return hiding[p] ~= nil
end

function HidingService.SpotKind(p: Player): SpotKind?
	local hide = hiding[p]
	return if hide ~= nil then hide.kind else nil
end

function HidingService.Eject(p: Player)
	leave(p, "eject")
end

-- Khoá chỗ trốn `seconds` giây: không ai vào được, bấm vào thì Blocked (Thành 15/12: canh vạch trượt bị đá ra
-- thì tủ khoá 10 giây). Người đang ở trong vẫn ra được.
function HidingService.LockSpot(spot: Model, seconds: number)
	lockedUntil[spot] = os.clock() + seconds
end

-- Lệnh debug

local function hideCommand(p: Player, arg: string?, value: string?)
	if arg == "eject" then
		HidingService.Eject(p)
	elseif arg == "max" and tonumber(value) then
		lockerMaxSeconds = tonumber(value) :: number -- áp dụng cho lần vào tủ sau
	end
	local hide = hiding[p]
	print(`[Debug] Trốn: {if hide then hide.kind else "không"} · khuất: {HidingService.IsHidden(p)} · tối đa tủ: {lockerMaxSeconds}s`)
end

function HidingService.Init(s: { [string]: any })
	services = s
end

function HidingService.Start()
	services.InteractionService.Register("HidingSpot", {
		HoldSeconds = Config.Hiding.HoldSeconds,
		States = { "Alive", "Hiding" },
		Text = "Hide / Leave",
		CanUse = function(p: Player, target: Instance): boolean
			local hide = hiding[p]
			if hide then
				return hide.spot == target -- đang trốn: chỉ ra khỏi chỗ của mình
			end
			if not target:IsA("Model") then
				return false
			end
			local left = (lockedUntil[target :: Model] or 0) - os.clock()
			if left > 0 then
				HidingService.Blocked:Fire(p, target :: Model, left)
				return false
			end
			return occupant[target :: Model] == nil
		end,
		OnComplete = function(p: Player, target: Instance)
			if hiding[p] then
				leave(p, "exit")
			else
				enter(p, target :: Model)
			end
		end,
	})

	services.PlayerState.Changed:Connect(function(p: Player, old: string, new: string)
		if old == "Hiding" and new ~= "Hiding" then
			release(p)
		end
	end)

	Players.PlayerRemoving:Connect(release)
	for _, p in Players:GetPlayers() do
		watchCharacter(p)
	end
	Players.PlayerAdded:Connect(watchCharacter)

	services.DebugService.Register("hide", hideCommand)

	for _, spot in CollectionService:GetTagged("HidingSpot") do
		openAtRest(spot)
	end
	CollectionService:GetInstanceAddedSignal("HidingSpot"):Connect(openAtRest)
end

return HidingService