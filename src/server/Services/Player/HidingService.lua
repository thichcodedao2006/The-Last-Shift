--!strict
-- Luật đi trốn: giữ E để vào/ra chỗ trốn có tag HidingSpot (Kind: Locker, Bed, Toilet).
--   - Vào chỗ trốn: State = Hiding ngay (chặn task, đồ, chạy).
--   - Locker: chỉ tính là trốn (IsHidden = true, Changed true) khi cửa tủ đã ĐÓNG hẳn.
--     Cửa mở lúc vào, tự đóng sau LockerCloseDelay; lúc cửa còn hở quái thấy như thường.
--   - Bed, Toilet: không có cửa, tính là trốn ngay khi vào.
--   - Tủ cho ở tối đa LockerMaxSeconds, hết giờ thì Eject.
-- Lệnh debug: /debug hide · /debug hide eject · /debug hide max <giây>
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Config = require(ReplicatedStorage.Shared.Config)

export type SpotKind = "Locker" | "Bed" | "Toilet"

type Hide = {
	spot: Model,
	kind: SpotKind,
	returnCFrame: CFrame, -- chỗ đứng trước khi vào, để trả về khi ra
	token: number,        -- mỗi lần vào một số mới, để hẹn giờ cũ biết mình lỗi thời
	concealed: boolean,   -- đã thật sự khuất (Locker: cửa đã đóng)
}

type Leaf = { part: BasePart, hinge: CFrame, sign: number }
type Locker = { leaves: { Leaf }, alpha: NumberValue, tween: Tween? }

local HidingService = {}

-- (p, hidden, spot): true khi đã khuất hẳn, false khi rời chỗ trốn sau khi đã khuất
HidingService.Changed = Signal.new() :: Signal.Signal<Player, boolean, Model?>

local services: { [string]: any } = {}
local hiding: { [Player]: Hide? } = {}   -- ai đang ở chỗ trốn nào
local occupant: { [Model]: Player? } = {} -- chỗ nào đang có người
local lockers: { [Model]: Locker } = {}   -- trạng thái cửa tủ, tạo khi dùng lần đầu
local nextToken = 0

local function rootOf(p: Player): BasePart?
	local char = p.Character
	return char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function kindOf(spot: Instance): SpotKind?
	local kind = spot:GetAttribute("Kind")
	if kind == "Locker" or kind == "Bed" or kind == "Toilet" then
		return kind
	end
	warn(`[HidingService] Kind sai ở {spot:GetFullName()}: {tostring(kind)} (cần Locker, Bed hoặc Toilet)`)
	return nil
end

-- Cửa tủ

local function lockerOf(spot: Model): Locker
	local existing = lockers[spot]
	if existing then
		return existing
	end
	local angle = math.rad(Config.Hiding.LockerDoorAngle)
	local bodyPos = (spot.PrimaryPart :: BasePart).Position
	local leaves: { Leaf } = {}
	for _, name in { "Door1", "Door2" } do
		local part = spot:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			local hinge = part:GetPivot() -- bản lề = pivot Builder đặt ở mép cửa
			local function centreAt(sign: number): Vector3
				return (hinge * CFrame.Angles(0, sign * angle, 0) * part.PivotOffset:Inverse()).Position
			end
			-- chiều mở ra ngoài: tâm cánh cửa đi xa thân tủ hơn
			local sign = if (centreAt(1) - bodyPos).Magnitude >= (centreAt(-1) - bodyPos).Magnitude then 1 else -1
			table.insert(leaves, { part = part, hinge = hinge, sign = sign })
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

	local root = rootOf(p)
	if root then
		root.Anchored = false
		root.CFrame = hide.returnCFrame
	end
	if hide.concealed then
		HidingService.Changed:Fire(p, false, hide.spot)
	end

	if hide.kind == "Locker" then
		local spot = hide.spot
		animate(spot, true, function()
			task.delay(Config.Hiding.LockerCloseDelay, function()
				if occupant[spot] == nil then -- có người khác vào thì để luồng của họ lo cửa
					animate(spot, false)
				end
			end)
		end)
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

	root.CFrame = primary.CFrame
	root.Anchored = true

	if kind == "Locker" then
		-- mở cửa → chờ một chút → tự đóng → lúc đó mới tính là trốn
		animate(spot, true, function()
			task.delay(Config.Hiding.LockerCloseDelay, function()
				local hide = hiding[p]
				if hide and hide.token == token then
					animate(spot, false, function()
						conceal(p, token)
					end)
				end
			end)
		end)
		task.delay(Config.Hiding.LockerMaxSeconds, function()
			local hide = hiding[p]
			if hide and hide.token == token then
				leave(p, "locker_timeout")
			end
		end)
	else
		conceal(p, token) -- Bed, Toilet: không có cửa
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

-- Lệnh debug

local function hideCommand(p: Player, arg: string?, value: string?)
	if arg == "eject" then
		HidingService.Eject(p)
	elseif arg == "max" and tonumber(value) then
		Config.Hiding.LockerMaxSeconds = tonumber(value) :: number -- áp dụng cho lần vào tủ sau
	end
	local hide = hiding[p]
	print(`[Debug] Trốn: {if hide then hide.kind else "không"} · khuất: {HidingService.IsHidden(p)} · tối đa tủ: {Config.Hiding.LockerMaxSeconds}s`)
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
			return target:IsA("Model") and occupant[target :: Model] == nil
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
end

return HidingService