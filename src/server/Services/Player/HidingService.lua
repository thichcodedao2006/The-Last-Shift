--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service kiểm soát luật chơi của việc đi trốn
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Config = require(ReplicatedStorage.Shared.Config)

export type SpotKind = "Locker" | "Bed" | "Toilet"

type Hide = {
	spot: Model,
	kind: SpotKind,
	returnCFrame: CFrame, -- chỗ đứng trước khi vào, để trả về khi ra
	token: number,        -- mỗi lần vào một số mới, để hẹn giờ cũ biết mình lỗi thời
}

local HidingService = {}

--Thêm Model so với signal gốc để gửi tính hiệu biết được spot đang trốn
HidingService.Changed = Signal.new() :: Signal.Signal<Player, boolean, Model?>

local services: { [string]: any } = {}
local hiding: { [Player]: Hide? } = {}   -- ai đang trốn ở đâu
local occupant: { [Model]: Player? } = {} -- chỗ nào đang có người
local nextToken = 0

--Lấy ra phần thân gốc của player
local function rootOf(p: Player): BasePart?
	local char = p.Character
	return char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
end

--Trả về SpotKind (Đảm bảo không xuất hiện loại nằm ngoài WorldContract)
local function kindOf(spot: Instance): SpotKind?
	local kind = spot:GetAttribute("Kind")
	if kind == "Locker" or kind == "Bed" or kind == "Toilet" then
		return kind
	end

	warn(`[HidingService] Kind sai ở {spot:GetFullName()}: {tostring(kind)} (cần Locker, Bed hoặc Toilet)`)
	return nil
end

-- Dọn dữ liệu và đưa nhân vật ra. Gọi khi player state bị thay đổi bởi một class bên ngoài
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
	HidingService.Changed:Fire(p, false, hide.spot)
end

--Gọi khi nhân vật thoát khỏi chỗ trốn chủ động. Chuyển state thành Alive
local function leave(p: Player, reason: string)
	if hiding[p] == nil then
		return
	end
	services.PlayerState.Request(p, "Alive", reason)
	release(p) -- nếu listener PlayerState.Changed đã release rồi thì dòng này không làm gì
end

--Gọi khi nhân vật trốn vào hiding spot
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
	hiding[p] = { spot = spot, kind = kind :: SpotKind, returnCFrame = root.CFrame, token = token }
	occupant[spot] = p

	root.CFrame = primary.CFrame
	root.Anchored = true
	HidingService.Changed:Fire(p, true, spot)

	--Hẹn giờ để đẩy người chơi ra khỏi Locker sau LockerMaxSeconds
	if kind == "Locker" then
		task.delay(Config.Hiding.LockerMaxSeconds, function()
			local hide = hiding[p]
			if hide and hide.token == token then
				leave(p, "locker_timeout")
			end
		end)
	end
end

-- Theo dõi nhân vật bị xóa (chết, reset) để đưa người chơi ra khỏi chỗ trốn
local function watchCharacter(p: Player)
	p.CharacterRemoving:Connect(function()
		leave(p, "character_removed")
	end)
end


function HidingService.IsHidden(p: Player): boolean
	return hiding[p] ~= nil
end

-- Trả về loại spot kind mà player đang trốn
function HidingService.SpotKind(p: Player): string?
	local hide = hiding[p]
	return if hide ~= nil then hide.kind else nil
end

function HidingService.Eject(p: Player) 
	leave(p, "eject")
end

function HidingService.Init(s: {[string] : any})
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

	-- State rời Hiding vì lý do khác (Dead...) thì giải phóng chỗ trốn
	services.PlayerState.Changed:Connect(function(p: Player, old: string, new: string)
		if old == "Hiding" and new ~= "Hiding" then
			release(p)
		end
	end)

	--Người chơi thoát game: giải phóng chỗ trốn
	Players.PlayerRemoving:Connect(release)

	-- Nhân vật bị xóa: cả người đã vào trước lẫn người vào sau
	for _, p in Players:GetPlayers() do
		watchCharacter(p)
	end
	Players.PlayerAdded:Connect(watchCharacter)
end

return HidingService