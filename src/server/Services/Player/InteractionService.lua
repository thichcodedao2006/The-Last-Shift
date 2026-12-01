--!strict
-- Giữ E để tương tác. Cụm khác đăng ký theo tag; server tự đếm thời gian giữ.
-- Client chỉ báo "Begin" và "Cancel": không có cách nào báo "xong" sớm.
-- Vật có mini game (spec.Minigame trả về loại): server không đếm giờ mà chờ client gửi MinigameResult;
-- "Done" chỉ được nhận sau số giây tối thiểu. Thả E không huỷ mini game; đi ra xa, đổi State, quá số giây
-- tối đa hay ShouldStop trả về lý do thì vẫn huỷ.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local Validate = require(ServerScriptService.Util.Validate)
local RoleService = require(script.Parent.RoleService)
local LineOfSight = require(ReplicatedStorage.Shared.Util.LineOfSight)

-- Server gắn tag này cho mọi vật đã đăng ký; client dùng nó để tìm vật trước mặt
local INTERACTABLE_TAG = "Interactable"

local InteractionService = {}

export type Spec = {
	HoldSeconds: number | (p: Player, target: Instance) -> number,
	MaxDistance: number?,                          -- mặc định Config.Interaction.DefaultRange
	States: { Types.PlayerStateName }?,            -- mặc định chỉ Alive
	Text: (string | ((target: Instance) -> string))?, -- chữ hiện trên màn hình, ví dụ "Đóng cửa"; hàm thì đọc lúc vật được thêm
	CanUse: ((p: Player, target: Instance) -> boolean)?,             -- điều kiện thêm
	OnComplete: (p: Player, target: Instance) -> (),                 -- giữ đủ thời gian
	OnCancel: ((p: Player, target: Instance, reason: string) -> ())?, -- "released", "moved", "state", "gone", "failed", "timeout" hoặc lý do của ShouldStop
	Minigame: ((p: Player, target: Instance) -> (string?, number?, number?))?, -- loại mini game, số giây tối thiểu, tối đa; nil thì giữ E
	ShouldStop: ((p: Player, target: Instance, minigame: string?) -> string?)?, -- kiểm mỗi frame khi đang giữ; trả về lý do thì huỷ
	RequireSight: boolean?, 
	DoneSound: boolean?,
	Compact: boolean?,
	Tap: ((target: Instance) -> boolean)?, -- true: bấm E một lần mở mini game, client không vẽ vòng giữ
	OnProgress: ((p: Player, target: Instance, part: number) -> ())?, -- mini game báo xong một phần (MG4: chìa thứ n)
}

type Target = { instance: Instance, tag: string }
type Hold = { id: string, target: Target, spec: Spec, endsAt: number, minigame: string?, minEnd: number? }

local specs: { [string]: Spec } = {}    -- tag → spec
local targets: { [string]: Target } = {} -- InteractId → vật
local holds: { [Player]: Hold } = {}    -- ai đang giữ E vào vật nào
local nextId = 0

local function rangeOf(spec: Spec): number
	return spec.MaxDistance or Config.Interaction.DefaultRange
end

local function stateAllowed(p: Player, spec: Spec): boolean
	local states = spec.States or { "Alive" }
	return Validate.StateIs(p, table.unpack(states))
end

local function clearAttributes(p: Player)
	p:SetAttribute("InteractId", "")
	p:SetAttribute("InteractStart", 0)
	p:SetAttribute("InteractEnd", 0)
	p:SetAttribute("InteractMinigame", "")
end

-- Người chơi có thấy vật không. Server không biết camera; góc nhìn thứ nhất nên lấy đầu nhân vật làm mắt
local function canSee(p: Player, spec: Spec, instance: Instance): boolean
	if spec.RequireSight == false then
		return true
	end
	local character = p.Character
	local head = character and character:FindFirstChild("Head")
	if character == nil or head == nil or not head:IsA("BasePart") then
		return false
	end
	return LineOfSight.CanSee(head.Position, instance, { character })
end


local function cancel(p: Player, reason: string)
	local hold = holds[p]
	if hold == nil then
		return
	end
	holds[p] = nil
	clearAttributes(p)
	local onCancel = hold.spec.OnCancel
	if onCancel then
		task.spawn(onCancel, p, hold.target.instance, reason)
	end
end

local function complete(p: Player, hold: Hold)
	holds[p] = nil
	clearAttributes(p)
	task.spawn(hold.spec.OnComplete, p, hold.target.instance)
end

-- Mỗi vật chỉ một người giữ cùng lúc
local function isBusy(id: string): boolean
	for _, hold in holds do
		if hold.id == id then
			return true
		end
	end
	return false
end

local function begin(p: Player, id: string)
	if holds[p] then
		return -- đang giữ E vào vật khác
	end
	local target = targets[id]
	if target == nil then
		return -- mã không tồn tại (gõ bừa hoặc vật đã bị xoá)
	end
	local spec = specs[target.tag]
	local instance = target.instance
	if not InteractionService.IsEnabled(instance) then
		return -- vật đang bị tắt (ví dụ cửa khóa)
	end
	if not stateAllowed(p, spec) then
		return
	end
	if not Validate.Near(p, instance, rangeOf(spec)) then
		return
	end
	if not canSee(p, spec, instance) then
		return -- bị tường chắn: client đã sửa thì không gửi, gửi được nghĩa là client cũ hoặc gian lận
	end
	if isBusy(id) then
		return
	end
	if spec.CanUse and not spec.CanUse(p, instance) then
		return
	end

	local minigame = spec.Minigame
	if minigame then
		local kind, minSeconds, maxSeconds = minigame(p, instance)
		if kind then
			local now = workspace:GetServerTimeNow()
			local minEnd = now + (minSeconds or 0)
			local endsAt = if maxSeconds then now + maxSeconds else math.huge -- quá mốc này thì huỷ "timeout"
			holds[p] = { id = id, target = target, spec = spec, endsAt = endsAt, minigame = kind, minEnd = minEnd }
			p:SetAttribute("InteractId", id)
			p:SetAttribute("InteractStart", now)
			p:SetAttribute("InteractEnd", minEnd)
			p:SetAttribute("InteractMinigame", kind)
			return
		end
	end

	local holdSeconds = spec.HoldSeconds
	local base = if type(holdSeconds) == "function" then holdSeconds(p, instance) else holdSeconds
	local seconds = base * RoleService.Stat(p, "TaskHoldTime")

	local now = workspace:GetServerTimeNow()
	holds[p] = { id = id, target = target, spec = spec, endsAt = now + seconds }
	p:SetAttribute("InteractId", id)
	p:SetAttribute("InteractStart", now)
	p:SetAttribute("InteractEnd", now + seconds)
end

local function update()
	local now = workspace:GetServerTimeNow()
	for p, hold in holds do
		local instance = hold.target.instance
		if instance.Parent == nil or targets[hold.id] == nil then
			cancel(p, "gone")
		elseif not InteractionService.IsEnabled(instance) then
			cancel(p, "disabled")
		elseif not stateAllowed(p, hold.spec) then
			cancel(p, "state")
		elseif not Validate.Near(p, instance, rangeOf(hold.spec)) then
			cancel(p, "moved")
		elseif now >= hold.endsAt then
			if hold.minigame then
				cancel(p, "timeout") -- mini game chỉ xong khi client báo "Done"
			else
				complete(p, hold)
			end
		else
			local shouldStop = hold.spec.ShouldStop
			local reason = if shouldStop then shouldStop(p, instance, hold.minigame) else nil
			if reason then
				cancel(p, reason)
			end
		end
	end
end

local function addTarget(tag: string, instance: Instance)
	if instance:GetAttribute("InteractId") ~= nil then
		warn(`[Interaction] {instance:GetFullName()} đã thuộc một tag tương tác khác; bỏ qua tag {tag}`)
		return
	end
	nextId += 1
	local id = tostring(nextId)
	local spec = specs[tag]
	targets[id] = { instance = instance, tag = tag }
	instance:SetAttribute("InteractId", id)
	local text = spec.Text
	instance:SetAttribute("InteractText", if type(text) == "function" then text(instance) else text or "")
	instance:SetAttribute("InteractRange", rangeOf(spec))
	instance:SetAttribute("InteractSight", spec.RequireSight ~= false)
	instance:SetAttribute("InteractStates", table.concat(spec.States or { "Alive" }, ",")) -- client ẩn "E" khi State không hợp
	instance:SetAttribute("InteractDoneSound", spec.DoneSound == true) -- "ting" lúc giữ E xong: chỉ loại nào Register với DoneSound = true
	instance:SetAttribute("InteractCompact", spec.Compact == true)
	instance:SetAttribute("InteractTap", spec.Tap ~= nil and spec.Tap(instance))
	CollectionService:AddTag(instance, INTERACTABLE_TAG)
end

local function removeTarget(instance: Instance)
	local id = instance:GetAttribute("InteractId")
	if typeof(id) ~= "string" then
		return
	end
	targets[id] = nil -- ai đang giữ vào vật này sẽ bị hủy ở frame sau ("gone")
	if instance.Parent then -- chỉ bị gỡ tag, vật vẫn còn: xoá dấu để đăng ký lại được
		instance:SetAttribute("InteractId", nil)
		instance:SetAttribute("InteractText", nil)
		instance:SetAttribute("InteractRange", nil)
		instance:SetAttribute("InteractSight", nil)
		instance:SetAttribute("InteractStates", nil)
		instance:SetAttribute("InteractDoneSound", nil)
		instance:SetAttribute("InteractCompact", nil)
		instance:SetAttribute("InteractTap", nil)
		CollectionService:RemoveTag(instance, INTERACTABLE_TAG)
	end
end

-- API công khai 

-- Tắt hoặc bật lại một vật: vật bị tắt thì client không hiện "E", server từ chối Begin
-- và hủy người đang giữ. Gọi được cả trước khi vật được đăng ký (ví dụ cửa khóa lúc dựng).
function InteractionService.SetEnabled(instance: Instance, enabled: boolean)
	instance:SetAttribute("InteractDisabled", if enabled then nil else true)
end

function InteractionService.IsEnabled(instance: Instance): boolean
	return instance:GetAttribute("InteractDisabled") ~= true
end


-- Mọi vật mang `tag` (Part hoặc Model) tương tác được theo `spec`, kể cả vật thêm vào sau
function InteractionService.Register(tag: string, spec: Spec)
	assert(specs[tag] == nil, `[Interaction] Tag "{tag}" đã được đăng ký`)
	specs[tag] = spec
	for _, instance in CollectionService:GetTagged(tag) do
		addTarget(tag, instance)
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(instance)
		addTarget(tag, instance)
	end)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(removeTarget)
end

function InteractionService.Start()
	for _, p in Players:GetPlayers() do
		clearAttributes(p)
	end
	Players.PlayerAdded:Connect(clearAttributes)
	Players.PlayerRemoving:Connect(function(p)
		holds[p] = nil
	end)

	Net.OnServer("Interact", function(p, id, phase)
		if phase == "Begin" then
			begin(p, id)
		elseif phase == "Cancel" then
			local hold = holds[p]
			if hold and hold.id == id and hold.minigame == nil then
				cancel(p, "released") -- mini game không huỷ khi thả E
			end
		end
		-- phase khác "Begin" và "Cancel" thì bỏ qua: Net chỉ biết đó là chuỗi
	end)

	Net.OnServer("MinigameResult", function(p, id, result)
		local hold = holds[p]
		if hold == nil or hold.id ~= id or hold.minigame == nil then
			return
		end
		if result == "Done" then
			local now = workspace:GetServerTimeNow()
			if now + Config.Interaction.MinigameEarlySeconds < (hold.minEnd or 0) then
				return -- báo xong sớm hơn thời gian tối thiểu: bỏ qua
			end
			if not Validate.Near(p, hold.target.instance, rangeOf(hold.spec)) then
				cancel(p, "moved")
				return
			end
			complete(p, hold)
		elseif result == "Fail" then
			cancel(p, "failed")
		elseif string.sub(result, 1, 9) == "Progress:" then
			local part = tonumber(string.sub(result, 10))
			local onProgress = hold.spec.OnProgress
			if onProgress and part then
				task.spawn(onProgress, p, hold.target.instance, part)
			end
		end
	end)

	RunService.Heartbeat:Connect(update)
end

return InteractionService