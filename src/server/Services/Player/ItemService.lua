--!strict
-- Services/Player/ItemService (cụm K3 Người chơi)
-- Túi 2 ô của từng người (Attribute Item1, Item2) và đồ nằm trên đất.
--   Nhặt: đồ trên đất mang tag "ItemPickup", đăng ký với InteractionService (bấm E).
--   Dùng: Remote UseItem(ô). Thả: Remote DropItem(ô), đồ rơi trước mặt để đồng đội nhặt.
--   Tác dụng từng món: bảng EFFECTS, gọi API công khai của cụm bị tác động (hợp đồng 4.1). Hàm trả false
--   (dùng không được: pin còn đầy, không có ai để cứu…) thì đồ còn nguyên và client hiện dòng báo (Fx "ItemNotice").
--   Pháo chuột không bấm dùng: KnockdownService tự Consume khi bị quái tóm.
--   Hàng test (ItemSpawn có TamTest = true): chỉ trong Studio khi Config.Items.TestRow bật; nhặt xong tự sinh lại.
--   Đồ rơi đầu đêm: SpawnNight(night), NightDirector gọi sau TaskService.BuildNight.
-- Lệnh debug: /debug item give <id> | use <ô> | drop <ô> | clear | list | night [đêm] (rải lại đồ đầu đêm)
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Defs = require(ReplicatedStorage.Shared.Defs)
local ItemDefs = require(ReplicatedStorage.Shared.Defs.ItemDefs)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local PlayerState = require(script.Parent.PlayerState)
local InteractionService = require(script.Parent.InteractionService)
local DebugService = require(script.Parent.Parent.Core.DebugService)

local PICKUP_TAG = "ItemPickup" -- đồ nằm trên đất, nhặt được
local SPAWN_TAG = "ItemSpawn"   -- điểm đồ rơi (World Contract)
local SLOT_KEYS = { "Item1", "Item2" }

local ItemService = {}

-- (p, id, vị trí lúc dùng)
ItemService.Used = Signal.new() :: Signal.Signal<Player, string, Vector3>

-- Tác dụng: trả về true thì món bị dùng mất. Bảng điền ở cuối file (cần các hàm bên dưới)
type Effect = (p: Player) -> boolean
local EFFECTS: { [string]: Effect } = {}
local services: { [string]: any } = {}

local USE_STATES: { [string]: boolean } = { Alive = true }

local bags: { [Player]: { string } } = {}
local dropFolder: Folder
local effectFolder: Folder -- chai đang bay, pháo sáng đang cháy
local testSpawnOf: { [Model]: BasePart } = {} -- đồ của hàng test → điểm sinh, để sinh lại

local function bagOf(p: Player): { string }
	local bag = bags[p]
	if bag == nil then
		bag = table.create(Config.Items.Slots, "")
		bags[p] = bag
	end
	return bag
end

-- Đồ cầm tay phải đổi theo ô (gán ở mục "Đồ cầm tay phải" bên dưới)
local onSlotChanged: ((Player, number) -> ())? = nil

local function setSlot(p: Player, slot: number, id: string)
	bagOf(p)[slot] = id
	p:SetAttribute(SLOT_KEYS[slot], id)
	if onSlotChanged then
		onSlotChanged(p, slot)
	end
end

-- Còn ô trống không
local function hasRoom(p: Player): boolean
	return table.find(bagOf(p), "") ~= nil
end

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Dòng báo ngắn trên ô đồ của người này (Hotbar nghe Fx "ItemNotice")
local function notice(p: Player, text: string)
	Net.FireClient("Fx", p, "ItemNotice", text)
end

-- Đồ trên đất ---------------------------------------------------------------

local function makeFallback(item: ItemDefs.ItemDef): Model
	local model = Instance.new("Model")
	local part = Instance.new("Part")
	part.Name = "Handle"
	part.Shape = item.Fallback.Shape
	part.Size = item.Fallback.Size
	part.Color = item.Fallback.Color
	part.Material = Enum.Material.SmoothPlastic
	part.Parent = model
	model.PrimaryPart = part
	return model
end

local function makeModel(item: ItemDefs.ItemDef): Model
	local folder = ServerStorage:FindFirstChild("ItemModels")
	local names = item.Models
	local source = if folder and #names > 0 then folder:FindFirstChild(names[math.random(#names)]) else nil
	local model = if source and source:IsA("Model") then source:Clone() else makeFallback(item)
	model.Name = item.Id
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
			d.Massless = true
		end
	end
	return model
end

-- Đặt đồ sao cho đáy khung bao chạm `floor`
local function placeOn(model: Model, floor: Vector3)
	local box, size = model:GetBoundingBox()
	local offset = box:ToObjectSpace(model:GetPivot())
	model:PivotTo(CFrame.new(floor + Vector3.new(0, size.Y / 2, 0)) * CFrame.Angles(0, math.random() * math.pi * 2, 0) * offset)
end

local function spawnPickup(id: string, floor: Vector3): Model?
	local item = Defs.Items[id]
	if item == nil then
		warn(`[Item] Không có món "{id}" trong Defs.Items`)
		return nil
	end
	local model = makeModel(item)
	model:SetAttribute("ItemId", id)
	placeOn(model, floor)
	model.Parent = dropFolder
	CollectionService:AddTag(model, PICKUP_TAG)
	return model
end

-- Mặt bàn hay sàn dưới điểm ItemSpawn (điểm là khối ẩn CanQuery = false, tia đi xuyên); không thấy thì lấy đáy điểm
local function floorBelow(part: BasePart): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { dropFolder }
	local from = part.Position + Vector3.new(0, part.Size.Y, 0)
	local hit = workspace:Raycast(from, Vector3.new(0, -Config.Items.SpawnRayDepth, 0), params)
	return if hit then hit.Position else part.Position - Vector3.new(0, part.Size.Y / 2, 0)
end

local function spawnTest(spawnPart: BasePart)
	local id = spawnPart:GetAttribute("ItemId")
	if typeof(id) ~= "string" or Defs.Items[id] == nil then
		warn(`[Item] {spawnPart:GetFullName()}: ItemId "{tostring(id)}" không có trong Defs.Items`)
		return
	end
	local model = spawnPickup(id, floorBelow(spawnPart))
	if model then
		testSpawnOf[model] = spawnPart
	end
end

-- Điểm sàn trước mặt người chơi để thả đồ
local function dropPoint(p: Player): Vector3?
	local root = rootOf(p)
	if root == nil then
		return nil
	end
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	local ahead = root.Position + (if look.Magnitude > 0 then look.Unit else Vector3.zero) * Config.Items.DropDistance
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { p.Character :: Instance, dropFolder }
	-- Dò từ thân người ra phía trước: có tường thì thả sát chân
	local wall = workspace:Raycast(root.Position, ahead - root.Position, params)
	if wall then
		ahead = root.Position
	end
	local hit = workspace:Raycast(ahead, Vector3.new(0, -Config.Items.DropRayDepth, 0), params)
	return if hit then hit.Position else ahead - Vector3.new(0, 3, 0)
end

-- API công khai (hợp đồng 4.1) ----------------------------------------------

-- Người chơi có được dùng đồ lúc này không; trả thêm lý do khi bị chặn
function ItemService.CanUse(p: Player): (boolean, string?)
	local state = PlayerState.Get(p)
	if not USE_STATES[state] then
		return false, `State {state}`
	end
	return true, nil
end

-- Bỏ một món vào ô trống đầu tiên; false khi đã đầy 2 ô hoặc mã không có
function ItemService.Give(p: Player, id: string): boolean
	if Defs.Items[id] == nil then
		return false
	end
	local bag = bagOf(p)
	for slot = 1, Config.Items.Slots do
		if bag[slot] == "" then
			setSlot(p, slot, id)
			return true
		end
	end
	return false
end

function ItemService.Has(p: Player, id: string): boolean
	return table.find(bagOf(p), id) ~= nil
end

-- Bỏ một món khỏi túi vì đã dùng, phát Used. Mọi đường dùng đồ đi qua đây.
-- Không kiểm CanUse: pháo chuột được KnockdownService dùng ngay lúc bị tóm.
function ItemService.Consume(p: Player, id: string): boolean
	local slot = table.find(bagOf(p), id)
	if slot == nil then
		return false
	end
	setSlot(p, slot, "")
	local root = rootOf(p)
	ItemService.Used:Fire(p, id, if root then root.Position else Vector3.zero)
	return true
end


-- Đồ rơi đầu đêm -------------------------------------------------------------------

local nightDrops: { Model } = {}

-- "PinDuPhong:2,ChaiThuyTinh:1" → { PinDuPhong = 2, ChaiThuyTinh = 1 }
local function parsePool(text: any): { [string]: number }
	local pool: { [string]: number } = {}
	if typeof(text) ~= "string" then
		return pool
	end
	for id, weight in string.gmatch(text, "([%w_]+)%s*:%s*([%d%.]+)") do
		pool[id] = tonumber(weight) or 0
	end
	return pool
end

-- Điểm có Dem ("1,2,3") thì chỉ dùng ở các đêm đó; không có Dem thì đêm nào cũng dùng
local function allowedOnNight(spawnPart: BasePart, night: number): boolean
	local dem = spawnPart:GetAttribute("Dem")
	if dem == nil then
		return true
	end
	for value in string.gmatch(tostring(dem), "%d+") do
		if tonumber(value) == night then
			return true
		end
	end
	return false
end

-- Điểm nằm ở khu bị chặn trong đêm (Config.Task.RulesByNight[night].Zones) thì không rơi đồ (Tiến 18/12)
local function zoneOpenOnNight(spawnPart: BasePart, night: number): boolean
	local rules = Config.Task.RulesByNight[night]
	local zones = rules and rules.Zones
	local zone = tonumber(spawnPart:GetAttribute("Zone"))
	if zones == nil or zone == nil then
		return true
	end
	return table.find(zones, zone) ~= nil
end

-- Bốc một phần tử theo trọng số
local function weightedPick<T>(rng: Random, entries: { { value: T, weight: number } }): T?
	local total = 0
	for _, entry in entries do
		total += entry.weight
	end
	if total <= 0 then
		return nil
	end
	local roll = rng:NextNumber() * total
	for _, entry in entries do
		roll -= entry.weight
		if roll <= 0 then
			return entry.value
		end
	end
	return entries[#entries].value
end

-- Món cho một điểm: ItemPool của điểm (chỉ món được rơi đêm này) làm trọng số; không khớp món nào thì lấy mọi món của đêm.
-- Trọng số nhân thêm Config.Items.DropWeight của món: món đắt ra ít hơn
local function itemFor(rng: Random, spawnPart: BasePart, allowed: { string }): string
	local pool = parsePool(spawnPart:GetAttribute("ItemPool"))
	local entries = {}
	for _, id in allowed do
		local weight = pool[id]
		if weight and weight > 0 then
			table.insert(entries, { value = id, weight = weight * (Config.Items.DropWeight[id] or 1) })
		end
	end
	if #entries == 0 then
		for _, id in allowed do
			table.insert(entries, { value = id, weight = Config.Items.DropWeight[id] or 1 })
		end
	end
	return weightedPick(rng, entries) or allowed[rng:NextInteger(1, #allowed)]
end

-- Rải đồ đầu đêm (NightDirector gọi một lần, sau TaskService.BuildNight)
function ItemService.SpawnNight(night: number)
	for _, model in nightDrops do
		testSpawnOf[model] = nil
		model:Destroy()
	end
	table.clear(nightDrops)

	local allowed = Config.Items.DropByNight[night]
	local range = Config.Items.DropCountByNight[night]
	if allowed == nil or range == nil or #allowed == 0 then
		print(`[Item] Đêm {night}: chưa có Config.Items.DropByNight / DropCountByNight, không rơi đồ`)
		return
	end
	local seed = Config.Dev.ItemSeed or (os.time() + math.random(0, 9999))
	local rng = Random.new(seed)

	local taskBuildings: { [string]: boolean } = {}
	for _, t in services.TaskService.Active() do
		taskBuildings[t.building] = true
	end

	local candidates: { { value: BasePart, weight: number } } = {}
	for _, spawnPart in CollectionService:GetTagged(SPAWN_TAG) do
		if not spawnPart:IsA("BasePart") or spawnPart:GetAttribute("TamTest") == true then
			continue
		end
		if
			not allowedOnNight(spawnPart, night)
			or not zoneOpenOnNight(spawnPart, night)
			or services.WorldService.IsSafe(spawnPart.Position)
		then
			continue
		end
		local building = spawnPart:GetAttribute("Building")
		local weight = if typeof(building) == "string" and taskBuildings[building] then Config.Items.TaskBuildingWeight else 1
		table.insert(candidates, { value = spawnPart, weight = weight })
	end
	-- Sắp theo tên để cùng seed thì cùng kết quả (thứ tự GetTagged không cố định)
	table.sort(candidates, function(a, b)
		return a.value:GetFullName() < b.value:GetFullName()
	end)

	local count = math.min(rng:NextInteger(range[1], range[#range]), #candidates)
	local placed: { string } = {}
	for _ = 1, count do
		local spawnPart = weightedPick(rng, candidates)
		if spawnPart == nil then
			break
		end
		for i, entry in candidates do
			if entry.value == spawnPart then
				table.remove(candidates, i) -- mỗi điểm tối đa một món
				break
			end
		end
		local id = itemFor(rng, spawnPart, allowed)
		local model = spawnPickup(id, floorBelow(spawnPart))
		if model then
			table.insert(nightDrops, model)
			table.insert(placed, `{id}@{spawnPart.Name}`)
		end
	end
	print(`[Item] Đêm {night}, seed {seed}: rơi {#placed} món: {table.concat(placed, ", ")}`)
end

-- Dùng, thả ---------------------------------------------------------------------

local function validSlot(slot: number): boolean
	return slot == math.floor(slot) and slot >= 1 and slot <= Config.Items.Slots
end

local function useSlot(p: Player, slot: number)
	if not validSlot(slot) then
		return
	end
	local id = bagOf(p)[slot]
	if id == "" then
		return
	end
	if not ItemService.CanUse(p) then
		return
	end
	local effect = EFFECTS[id]
	if effect == nil then
		return
	end
	if effect(p) and bagOf(p)[slot] == id then
		setSlot(p, slot, "")
		local root = rootOf(p)
		ItemService.Used:Fire(p, id, if root then root.Position else Vector3.zero)
	end
end

local function dropSlot(p: Player, slot: number)
	if not validSlot(slot) then
		return
	end
	local id = bagOf(p)[slot]
	if id == "" or not ItemService.CanUse(p) then
		return
	end
	local floor = dropPoint(p)
	if floor == nil then
		return
	end
	setSlot(p, slot, "")
	spawnPickup(id, floor)
end

-- Đồ cầm tay phải (Nam 16/12) -----------------------------------------------------
-- Bấm 1 / 2 chọn ô (client báo SelectItem): bản sao model của món đó hàn vào RightHand, Attribute HeldItem (mã món)
-- trên character để client giơ tay phải (Controllers/Player/HandPose). Dùng hết, thả, bỏ chọn, trốn, nằm bò hay
-- chết thì gỡ model và xoá HeldItem: tay phải hạ xuống. Chỉ là hình, không va chạm, không chặn tia nhìn.
local HELD_NAME = "DoCamTay"
type Held = { slot: number, id: string, model: Model? }
local held: { [Player]: Held } = {}

local function clearHeld(p: Player)
	local h = held[p]
	if h and h.model then
		h.model:Destroy()
		h.model = nil
	end
	local character = p.Character
	if character and character:GetAttribute("HeldItem") ~= nil then
		character:SetAttribute("HeldItem", nil)
	end
end

local function refreshHeld(p: Player)
	local h = held[p]
	local id = if h then bagOf(p)[h.slot] or "" else ""
	local character = p.Character
	if h and h.model and h.model.Parent == character and h.id == id and PlayerState.Get(p) == "Alive" then
		return -- đang cầm đúng món
	end
	clearHeld(p)
	if h == nil or id == "" or character == nil or PlayerState.Get(p) ~= "Alive" then
		return
	end
	local item = Defs.Items[id]
	local hand = character:FindFirstChild("RightHand")
	local grip = hand and hand:FindFirstChild("RightGripAttachment")
	if item == nil or hand == nil or not hand:IsA("BasePart") or grip == nil or not grip:IsA("Attachment") then
		return
	end
	local cfg = Config.Items.Held
	local model = makeModel(item)
	model.Name = HELD_NAME
	local _, size = model:GetBoundingBox()
	local longest = math.max(size.X, size.Y, size.Z)
	if longest > cfg.MaxSize then
		model:ScaleTo(model:GetScale() * cfg.MaxSize / longest)
	end
	-- tâm khung bao đặt ở điểm cầm của bàn tay phải
	local box = model:GetBoundingBox()
	model:PivotTo(grip.WorldCFrame * cfg.Offset * box:ToObjectSpace(model:GetPivot()))
	for _, d in model:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("ProximityPrompt") or d:IsA("ClickDetector") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = false
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
			d.CastShadow = false
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = hand
			weld.Part1 = d
			weld.Parent = d
		end
	end
	model.Parent = character
	h.id = id
	h.model = model
	character:SetAttribute("HeldItem", id)
end

local function selectSlot(p: Player, slot: number)
	if slot == 0 then
		clearHeld(p)
		held[p] = nil
		return
	end
	if not validSlot(slot) then
		return
	end
	local h = held[p]
	if h and h.slot == slot then
		refreshHeld(p)
		return
	end
	clearHeld(p)
	held[p] = { slot = slot, id = "", model = nil }
	refreshHeld(p)
end

onSlotChanged = function(p: Player, slot: number)
	local h = held[p]
	if h and h.slot == slot then
		refreshHeld(p)
	end
end

-- Nhặt ---------------------------------------------------------------------------

local function onPickup(p: Player, target: Instance)
	if target.Parent == nil or not target:IsA("Model") then
		return -- người khác vừa nhặt
	end
	local id = target:GetAttribute("ItemId")
	if typeof(id) ~= "string" or not ItemService.Give(p, id) then
		return
	end
	local spawnPart = testSpawnOf[target]
	testSpawnOf[target] = nil
	target:Destroy()
	if spawnPart and Config.Items.TestRow then
		task.delay(Config.Items.TestRespawnSeconds, function()
			if spawnPart.Parent then
				spawnTest(spawnPart)
			end
		end)
	end
end

function ItemService.Init(s: { [string]: any })
	services = s -- chỉ lưu tham chiếu (quy ước 2)
	dropFolder = Instance.new("Folder")
	dropFolder.Name = "ItemDrops"
	effectFolder = Instance.new("Folder")
	effectFolder.Name = "ItemEffects"
end

function ItemService.Start()
	dropFolder.Parent = workspace
	effectFolder.Parent = workspace

	local function setup(p: Player)
		bags[p] = nil
		for slot = 1, Config.Items.Slots do
			setSlot(p, slot, "")
		end
	end
	for _, p in Players:GetPlayers() do
		setup(p)
	end
	Players.PlayerAdded:Connect(setup)
	Players.PlayerRemoving:Connect(function(p)
		bags[p] = nil
	end)

	InteractionService.Register(PICKUP_TAG, {
		HoldSeconds = Config.Items.PickupHoldSeconds,
		MaxDistance = Config.Items.PickupRange,
		Text = function(target: Instance): string
			local item = Defs.Items[target:GetAttribute("ItemId") :: any]
			return `Pick up {if item then item.Name else "item"}`
		end,
		CanUse = function(p: Player, _target: Instance): boolean
			return hasRoom(p)
		end,
		OnComplete = onPickup,
	})

	Net.OnServer("UseItem", useSlot)
	Net.OnServer("DropItem", dropSlot)
	Net.OnServer("SelectItem", selectSlot)
	-- Đồ cầm tay: hồi sinh thì bỏ chọn (client cũng bỏ), đổi trạng thái thì gỡ hoặc gắn lại
	local function watchCharacter(p: Player)
		p.CharacterAdded:Connect(function(character)
			held[p] = nil
			-- MacDongPhuc (ApplyDescription) thay mới tay: hàn lại món vào RightHand mới
			character.ChildAdded:Connect(function(child)
				if child.Name == "RightHand" then
					task.defer(function()
						clearHeld(p)
						refreshHeld(p)
					end)
				end
			end)
		end)
	end
	for _, p in Players:GetPlayers() do
		watchCharacter(p)
	end
	Players.PlayerAdded:Connect(watchCharacter)
	Players.PlayerRemoving:Connect(function(p)
		held[p] = nil
	end)
	PlayerState.Changed:Connect(function(p: Player, _old: string, _new: string)
		refreshHeld(p)
	end)

	if Config.Items.TestRow and RunService:IsStudio() then
		local count = 0
		for _, spawnPart in CollectionService:GetTagged(SPAWN_TAG) do
			if spawnPart:IsA("BasePart") and spawnPart:GetAttribute("TamTest") == true then
				spawnTest(spawnPart)
				count += 1
			end
		end
		print(`[Item] Hàng test: {count} món trước chỗ spawn (Config.Items.TestRow)`)
	end

	DebugService.Register("item", function(p: Player, action: string?, arg: string?)
		if action == "give" and arg then
			print(`[Item] give {arg}: {ItemService.Give(p, arg)}`)
		elseif action == "use" then
			useSlot(p, tonumber(arg) or 1)
		elseif action == "drop" then
			dropSlot(p, tonumber(arg) or 1)
		elseif action == "clear" then
			for slot = 1, Config.Items.Slots do
				setSlot(p, slot, "")
			end
		elseif action == "night" then
			ItemService.SpawnNight(tonumber(arg) or services.NightDirector.Night())
		elseif action == "list" then
			local ids = {}
			for id in Defs.Items do
				table.insert(ids, id)
			end
			table.sort(ids)
			print(`[Item] Túi: {table.concat(bagOf(p), " | ")}. Mã: {table.concat(ids, ", ")}`)
		else
			print("[Item] Cách dùng: /debug item give <id> | use <ô> | drop <ô> | clear | list | night [đêm]")
		end
	end)
end

-- Tác dụng 8 món ---------------------------------------------------------------

local function headOf(p: Player): BasePart?
	local character = p.Character
	local head = character and character:FindFirstChild("Head")
	return if head and head:IsA("BasePart") then head else nil
end

-- Chai thuỷ tinh: bay vòng cung theo hướng nhìn, chạm gì thì vỡ và phát tiếng ồn ở chỗ vỡ (dụ quái tới)
local function throwBottle(p: Player): boolean
	local head = headOf(p)
	local item = Defs.Items.ChaiThuyTinh
	if head == nil or item == nil then
		return false
	end
	local cfg = Config.Items.ChaiThuyTinh
	local look = services.FlashlightService.Look(p)
	look = if look.Magnitude > 0 then look.Unit else head.CFrame.LookVector
	local model = makeModel(item)
	local position = head.Position + look * 1.5
	local velocity = look * cfg.Speed + Vector3.new(0, cfg.Lift, 0)
	model:PivotTo(CFrame.new(position))
	model.Parent = effectFolder

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { p.Character :: Instance, effectFolder, dropFolder }

	task.spawn(function()
		local elapsed = 0
		local hitAt: Vector3? = nil
		while elapsed < cfg.MaxSeconds and model.Parent do
			local dt = RunService.Heartbeat:Wait()
			elapsed += dt
			velocity -= Vector3.new(0, cfg.Gravity * dt, 0)
			local step = velocity * dt
			local hit = workspace:Raycast(position, step, params)
			if hit then
				hitAt = hit.Position
				break
			end
			position += step
			model:PivotTo(CFrame.lookAt(position, position + velocity) * CFrame.Angles(elapsed * 12, 0, 0))
		end
		local at = hitAt or position
		model:Destroy()
		services.NoiseService.Emit(at, Config.Noise.Bottle, "bottle")
		print(`[Item] Chai của {p.Name} vỡ, tiếng ồn {Config.Noise.Bottle} stud`)
	end)
	return true
end

-- Pháo sáng (góp ý 11/12 #5, Nam 16/12): quăng theo hướng nhìn, bay vòng cung (cùng kiểu chai thuỷ tinh), đã cháy
-- sáng từ lúc rời tay. Chạm sàn thì nằm đó; đập tường hay trần thì rơi thẳng xuống sàn bên dưới. Nằm yên rồi mới
-- tính PhaoSang.Seconds giây sáng (và báo LightingService), hết giờ thì tắt. Bay quá MaxSeconds thì rơi tại chỗ.
local function flarePart(cfg: any, size: Vector3): (Part, PointLight)
	local part = Instance.new("Part")
	part.Name = "PhaoSang"
	part.Shape = Enum.PartType.Cylinder
	part.Size = Vector3.new(size.Y, size.X, size.X) -- trục trụ theo X: dài theo X
	part.Color = cfg.Color
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	local light = Instance.new("PointLight")
	light.Color = cfg.Color
	light.Range = cfg.Radius
	light.Brightness = cfg.Brightness
	light.Shadows = true
	light.Parent = part
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(cfg.Color)
	sparks.LightEmission = 1
	sparks.Rate = 40
	sparks.Lifetime = NumberRange.new(0.3, 0.7)
	sparks.Speed = NumberRange.new(2, 5)
	sparks.SpreadAngle = Vector2.new(30, 30)
	sparks.Size = NumberSequence.new(0.15, 0)
	sparks.Acceleration = Vector3.new(0, 4, 0) -- tia lửa bốc lên dù pháo nằm ngang
	sparks.EmissionDirection = Enum.NormalId.Right -- đầu cháy ở mặt +X của trụ
	sparks.Parent = part
	return part, light
end

local function lightFlare(p: Player): boolean
	local head = headOf(p)
	local item = Defs.Items.PhaoSang
	if head == nil or item == nil then
		return false
	end
	local cfg = Config.Items.PhaoSang
	local throw = cfg.Throw
	local look = services.FlashlightService.Look(p)
	look = if look.Magnitude > 0 then look.Unit else head.CFrame.LookVector
	local part = flarePart(cfg, item.Fallback.Size)
	local position = head.Position + look * 1.5
	local velocity = look * throw.Speed + Vector3.new(0, throw.Lift, 0)
	part.CFrame = CFrame.lookAt(position, position + velocity) * CFrame.Angles(0, math.pi / 2, 0)
	part.Parent = effectFolder

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { p.Character :: Instance, effectFolder, dropFolder }

	task.spawn(function()
		local elapsed = 0
		local landed: RaycastResult? = nil
		while elapsed < throw.MaxSeconds and part.Parent do
			local dt = RunService.Heartbeat:Wait()
			elapsed += dt
			velocity -= Vector3.new(0, throw.Gravity * dt, 0)
			local step = velocity * dt
			local hit = workspace:Raycast(position, step, params)
			if hit then
				if hit.Normal.Y >= throw.FloorNormalY then
					landed = hit
				else
					-- tường, trần: lùi ra khỏi mặt vừa đập rồi rơi thẳng xuống
					position = hit.Position + hit.Normal * 0.3
					landed = workspace:Raycast(position, Vector3.new(0, -throw.FallDepth, 0), params)
				end
				break
			end
			position += step
			-- xoay lộn vòng khi bay
			part.CFrame = CFrame.new(position) * CFrame.Angles(elapsed * throw.Spin, elapsed * throw.Spin * 0.6, 0)
		end
		if part.Parent == nil then
			return
		end
		if landed == nil then
			landed = workspace:Raycast(position, Vector3.new(0, -throw.FallDepth, 0), params)
		end
		local at = if landed then landed.Position else position
		local up = if landed then landed.Normal else Vector3.yAxis
		-- nằm ngang trên mặt sàn, hướng ngẫu nhiên
		local yaw = math.random() * math.pi * 2
		local flat = CFrame.fromAxisAngle(up, yaw) * Vector3.xAxis
		flat = (flat - up * flat:Dot(up))
		flat = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.xAxis
		local radius = part.Size.Y / 2
		part.CFrame = CFrame.fromMatrix(at + up * radius, flat, up)
		services.LightingService.AddLight(part.Position, cfg.Radius, cfg.Seconds)
		task.delay(cfg.Seconds, function()
			part:Destroy()
		end)
	end)
	return true
end

-- Băng gạc: đồng đội đang nằm bò gần nhất trong tầm
local function downedNear(p: Player, range: number): Player?
	local root = rootOf(p)
	if root == nil then
		return nil
	end
	local best: Player? = nil
	local bestDistance = range
	for _, other in Players:GetPlayers() do
		local otherRoot = rootOf(other)
		if other ~= p and otherRoot and PlayerState.Get(other) == "Downed" then
			local distance = (otherRoot.Position - root.Position).Magnitude
			if distance <= bestDistance then
				best, bestDistance = other, distance
			end
		end
	end
	return best
end

EFFECTS.PinDuPhong = function(p: Player): boolean
	local battery = p:GetAttribute("Battery")
	if typeof(battery) == "number" and battery >= 0.99 then
		notice(p, "Flashlight battery is full")
		return false
	end
	services.FlashlightService.Recharge(p)
	return true
end

EFFECTS.NuocTangLuc = function(p: Player): boolean
	local stamina = p:GetAttribute("Stamina")
	if typeof(stamina) == "number" and stamina >= 0.99 then
		notice(p, "Stamina is full")
		return false
	end
	services.MovementService.AddStamina(p, Config.Items.NuocTangLuc.Stamina)
	return true
end

EFFECTS.ChaiThuyTinh = throwBottle

EFFECTS.BangCoChan = function(p: Player): boolean
	local cfg = Config.Items.BangCoChan
	services.MovementService.AddSpeed(p, "BangCoChan", cfg.SpeedMult, cfg.Seconds)
	return true
end

EFFECTS.ChiaVanNang = function(p: Player): boolean
	local root = rootOf(p)
	if root and services.TaskService.SkipKeyStep(p, root.Position, Config.Items.ChiaVanNang.Range) then
		return true
	end
	notice(p, "Stand next to a locked door to use it")
	return false
end

EFFECTS.BangGac = function(p: Player): boolean
	local cfg = Config.Items.BangGac
	local target = downedNear(p, cfg.Range)
	if target == nil then
		notice(p, "No downed teammate nearby")
		return false
	end
	services.KnockdownService.Revive(target, p, "bandage")
	if PlayerState.Get(target) ~= "Alive" then
		return false -- không đỡ dậy được (vừa chết…)
	end
	services.SanityService.Change(target, cfg.Sanity, "BangGac")
	return true
end

EFFECTS.PhaoSang = lightFlare

EFFECTS.PhaoChuot = function(p: Player): boolean
	notice(p, "No need to use it: it goes off by itself when a monster grabs you")
	return false
end

return ItemService
