--!strict
-- Bóng ma ngẫu nhiên trong lúc chơi (K5, 28/12). Config.Sighting. Không cảnh nào trừ sanity.
--   Far       ma đứng yên ở xa (cuối hành lang, bên kia sân); nhìn một lúc hoặc lại gần thì tan.
--   Window    đang ở trong toà: ma đứng ngoài cửa sổ nhìn vào; lại gần thì mất.
--   Cross     ma lướt ngang phía sau một khung cửa đang mở trước mặt.
--   Approach  ma đứng xa trước mặt, không bị nhìn thì chạy lại gần, đủ gần thì camera quay về phía nó, nó lao vào mặt (jumpscare).
-- Far, Window, Cross: mỗi người mỗi cảnh một lần một đêm, theo giới hạn "chỉ thấy" (ScareService.TrySight).
-- Approach: tính như hù thấy ma (ScareService.TryGhost: MaxPerNight, CooldownSeconds), không ra hai lần liền.
-- Mỗi CheckSeconds, người nào đủ điều kiện thì gieo lần lượt từng cảnh theo thứ tự ngẫu nhiên, trúng cảnh nào mà tìm
-- được chỗ đứng thì chạy cảnh đó. Server chọn chỗ; client Monsters/SightingFx dựng ma, chỉ người đó thấy.
-- Hai người cùng chỗ: người sau không gặp cảnh cách chỗ hù của người trước dưới CrowdRange stud, lần gieo sau thử lại.
-- Lệnh debug: /debug sight far | window | cross | approach → chạy ngay nếu có chỗ | /debug sight info
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local SightingService = {}

local WINDOW_TAG = "Window"
local DOOR_TAG = "Door"
local BUILDING_TAG = "Building"
local CRY_TAG = "CryGirl"
local BODY = Vector3.new(2.5, 6, 2.5) -- khung trống cần có để ma đứng
local FACE_HEIGHT = 5.5 -- stud: mặt ma cách chân
local SEE_THROUGH = 0.3 -- part trong hơn mức này (kính) không chắn tầm nhìn
local MAX_PASS = 8 -- số lớp kính tối đa một tia được đi xuyên

type Spot = { at: CFrame, extra: any }

local services: { [string]: any } = {}
local done: { [Player]: { [string]: boolean } } = {} -- cảnh đã gặp trong đêm
local rng = Random.new()

local function rootOf(p: Player): BasePart?
	local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function headOf(p: Player): Vector3?
	local head = p.Character and p.Character:FindFirstChild("Head")
	return if head and head:IsA("BasePart") then head.Position else nil
end

local function flat(v: Vector3): Vector3?
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-3 then f.Unit else nil
end

local function characters(): { Instance }
	local list: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	return list
end

local function solidParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = characters()
	params.RespectCanCollide = true
	return params
end

-- Nhìn thấy `to` từ `from` (đi xuyên kính). ignore: vật bỏ qua (khung cửa sổ: khối va chạm của khung phủ kín cả ô kính)
local function sees(from: Vector3, to: Vector3, ignore: Instance?): boolean
	local params = solidParams()
	params.RespectCanCollide = false
	if ignore then
		params:AddToFilter(ignore)
	end
	for _ = 1, MAX_PASS do
		local hit = workspace:Raycast(from, to - from, params)
		if hit == nil then
			return true
		end
		if hit.Instance:IsA("Terrain") or hit.Instance.Transparency < SEE_THROUGH then
			return false
		end
		params:AddToFilter(hit.Instance)
	end
	return false
end

-- Đủ chỗ trống cho thân ma khi chân ở `feet`
local function bodyFits(feet: Vector3): boolean
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = characters()
	overlap.RespectCanCollide = true
	return #workspace:GetPartBoundsInBox(CFrame.new(feet + Vector3.new(0, BODY.Y / 2 + 0.6, 0)), BODY, overlap) == 0
end

-- Mặt sàn dưới `pos` nếu đủ chỗ cho ma đứng và ngoài khu an toàn
local function standAt(pos: Vector3): Vector3?
	local hit = workspace:Raycast(pos, Vector3.new(0, -14, 0), solidParams())
	if hit == nil or hit.Normal.Y < 0.7 or hit.Material == Enum.Material.Water then
		return nil
	end
	if not bodyFits(hit.Position) then
		return nil
	end
	return if services.WorldService.IsSafe(hit.Position) then nil else hit.Position
end

local function facing(feet: Vector3, viewer: Vector3): CFrame
	return CFrame.lookAt(feet, Vector3.new(viewer.X, feet.Y, viewer.Z))
end

-- Thấy được cả thân dưới lẫn đầu
local function visible(eye: Vector3, feet: Vector3): boolean
	return sees(eye, feet + Vector3.new(0, 2, 0)) and sees(eye, feet + Vector3.new(0, 5.5, 0))
end

local function buildingAt(pos: Vector3): boolean
	for _, part in CollectionService:GetTagged(BUILDING_TAG) do
		if part:IsA("BasePart") then
			local rel = part.CFrame:PointToObjectSpace(pos)
			local half = part.Size / 2
			if math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z then
				return true
			end
		end
	end
	return false
end

local function shuffled<T>(list: { T }): { T }
	local copy = table.clone(list)
	rng:Shuffle(copy)
	return copy
end

-- Chỗ đứng trước mặt, cách min–max stud, nhìn thấy được
local function aheadSpot(eye: Vector3, look: Vector3, min: number, max: number): Vector3?
	local c = Config.Sighting
	for _, distance in shuffled({ min, (min * 2 + max) / 3, (min + max * 2) / 3, max }) do
		for _, angle in shuffled(c.Angles) do
			local dir = CFrame.Angles(0, math.rad(angle), 0):VectorToWorldSpace(look)
			local feet = standAt(eye + dir * distance + Vector3.new(0, 1, 0))
			if feet and visible(eye, feet) then
				return feet
			end
		end
	end
	return nil
end

local function farSpot(eye: Vector3, look: Vector3): Spot?
	local c = Config.Sighting.Far
	local feet = aheadSpot(eye, look, c.MinRange, c.MaxRange)
	return if feet then { at = facing(feet, eye), extra = nil } else nil
end

-- Thử xa trước. standAt đã loại chỗ kẹt tường, bàn ghế; visible loại chỗ bị che
local function approachSpot(eye: Vector3, look: Vector3): Spot?
	for _, distance in Config.Sighting.Approach.Distances do
		local feet = aheadSpot(eye, look, distance, distance)
		if feet then
			return { at = facing(feet, eye), extra = nil }
		end
	end
	return nil
end

local function windowSpot(eye: Vector3, look: Vector3): Spot?
	local c = Config.Sighting.Window
	if not buildingAt(eye) then
		return nil
	end
	local pool: { BasePart } = {}
	for _, pane in CollectionService:GetTagged(WINDOW_TAG) do
		if pane:IsA("BasePart") and pane:IsDescendantOf(workspace) then
			local offset = pane.Position - eye
			local dir = flat(offset)
			if dir and offset.Magnitude >= c.MinRange and offset.Magnitude <= c.MaxRange and look:Dot(dir) >= c.LookDot then
				table.insert(pool, pane)
			end
		end
	end
	for _, pane in shuffled(pool) do
		local size = pane.Size
		local axis = if size.X <= size.Y and size.X <= size.Z then pane.CFrame.RightVector
			elseif size.Y <= size.Z then pane.CFrame.UpVector
			else pane.CFrame.LookVector
		local out = flat(axis)
		if out == nil or math.abs(axis.Y) > 0.5 then
			continue
		end
		if out:Dot(pane.Position - eye) < 0 then
			out = -out
		end
		-- chỉ cửa sổ tầng 1: chân ma không thấp hơn tâm kính quá MaxDrop. Không xét khối Building: khối đó phủ rộng ra
		-- ngoài tường vài stud nên chỗ sát cửa sổ vẫn nằm trong khối
		-- Nhiều cửa sổ cao hơn đầu người: nâng ma lên cho mặt ló khỏi mép dưới kính, phần chân khuất sau tường
		local half = (math.abs(pane.CFrame.RightVector.Y) * size.X + math.abs(pane.CFrame.UpVector.Y) * size.Y
			+ math.abs(pane.CFrame.LookVector.Y) * size.Z) / 2
		local sill = pane.Position.Y - half
		for _, distance in c.Outside do
			local ground = standAt(pane.Position + out * distance)
			if ground == nil or pane.Position.Y - ground.Y > c.MaxDrop then
				continue
			end
			local feet = Vector3.new(ground.X, math.max(ground.Y, sill + c.FaceAboveSill - FACE_HEIGHT), ground.Z)
			if (feet.Y == ground.Y or bodyFits(feet)) and sees(eye, feet + Vector3.new(0, FACE_HEIGHT, 0), pane.Parent) then
				return { at = facing(feet, eye), extra = nil }
			end
		end
	end
	return nil
end

-- Đường lướt ngang sau khung cửa đang mở: từ mép này sang mép kia, tường hai bên cửa che hai đầu
local function crossSpot(eye: Vector3, look: Vector3): Spot?
	local c = Config.Sighting.Cross
	local pool: { Vector3 } = {}
	for _, door in CollectionService:GetTagged(DOOR_TAG) do
		if door:IsA("Model") and door:GetAttribute("Open") == true and door:GetAttribute("LoaiCua") ~= "CuaSo" then
			local tam = door:GetAttribute("TamCua")
			local center = if typeof(tam) == "Vector3" then tam else door:GetBoundingBox().Position
			local offset = center - eye
			local dir = flat(offset)
			if dir and offset.Magnitude >= c.MinRange and offset.Magnitude <= c.MaxRange and look:Dot(dir) >= c.LookDot
				and math.abs(offset.Y) < 5 then
				table.insert(pool, center)
			end
		end
	end
	for _, center in shuffled(pool) do
		local dir = flat(center - eye) :: Vector3
		local side = dir:Cross(Vector3.yAxis)
		local middle = standAt(center + dir * c.Behind)
		if middle == nil or not visible(eye, middle) then
			continue
		end
		local from = standAt(middle - side * c.HalfPath + Vector3.new(0, 3, 0))
		local to = standAt(middle + side * c.HalfPath + Vector3.new(0, 3, 0))
		local waist = Vector3.new(0, 3, 0)
		if from == nil or to == nil or math.abs(from.Y - to.Y) > 1
			or workspace:Raycast(from + waist, to - from, solidParams()) then
			continue
		end
		if rng:NextNumber() < 0.5 then
			from, to = to, from
		end
		return { at = CFrame.lookAt(from, Vector3.new(to.X, from.Y, to.Z)), extra = to }
	end
	return nil
end

type Kind = { name: string, find: (Vector3, Vector3) -> Spot?, ghost: boolean }
local KINDS: { Kind } = {
	{ name = "Far", find = farSpot, ghost = false },
	{ name = "Window", find = windowSpot, ghost = false },
	{ name = "Cross", find = crossSpot, ghost = false },
	{ name = "Approach", find = approachSpot, ghost = true },
}

-- Bé gái khóc đang ở gần, đang giữ E / chơi mini game, đang đánh boss, đang ở khu an toàn: không gieo
local function free(p: Player, root: BasePart): boolean
	local interacting = p:GetAttribute("InteractId")
	if type(interacting) == "string" and interacting ~= "" then
		return false
	end
	if p:GetAttribute("BossIn") == true or services.WorldService.IsSafe(root.Position) then
		return false
	end
	for _, girl in CollectionService:GetTagged(CRY_TAG) do
		if girl:IsA("BasePart") and (girl.Position - root.Position).Magnitude < Config.Sighting.CryGirlRange then
			return false
		end
	end
	return true
end

local function play(p: Player, kind: Kind, force: boolean): boolean
	local c = Config.Sighting
	local eye = headOf(p)
	local look = flat(services.FlashlightService.Look(p))
	if eye == nil or look == nil then
		return false
	end
	local spot = kind.find(eye, look)
	if spot == nil then
		return false
	end
	local seconds = (c :: any)[kind.name].HoldSeconds
	local try = if kind.ghost then services.ScareService.TryGhost else services.ScareService.TrySight
	if not try(p, kind.name, seconds, spot.at.Position, force) then
		return false
	end
	Net.FireClient("Fx", p, "Sighting", kind.name, spot.at, spot.extra)
	print(`[SightingService] {p.Name}: {kind.name} cách {math.round((spot.at.Position - eye).Magnitude)} stud`)
	return true
end

local function step()
	local c = Config.Sighting
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	if nightState and nightState:GetAttribute("RollCallBy") ~= nil then
		return -- đang điểm danh: ai trượt sẽ bị hù phạt
	end
	for _, p in Players:GetPlayers() do
		local root = rootOf(p)
		if root == nil or not services.ScareService.IsQuiet(p) or not free(p, root) then
			continue
		end
		local seen = done[p] or {}
		done[p] = seen
		for _, kind in shuffled(KINDS) do
			if (kind.ghost or not seen[kind.name]) and rng:NextNumber() < (c :: any)[kind.name].Chance and play(p, kind, false) then
				seen[kind.name] = true
				break
			end
		end
	end
end

local function debugCommand(p: Player, action: string?)
	for _, kind in KINDS do
		if string.lower(kind.name) == action then
			if not play(p, kind, true) then
				warn(`[SightingService] {kind.name}: không có chỗ hợp lệ trước mặt, hoặc đang trong cảnh hù khác`)
			end
			return
		end
	end
	local names = {}
	for name in done[p] or {} do
		table.insert(names, name)
	end
	print(`[SightingService] {p.Name} đã gặp trong đêm: {table.concat(names, ", ")}; yên: {services.ScareService.IsQuiet(p)}`)
end

function SightingService.Init(s: { [string]: any })
	services = s
end

function SightingService.Start()
	Players.PlayerRemoving:Connect(function(p: Player)
		done[p] = nil
	end)
	services.NightDirector.Ended:Connect(function()
		table.clear(done)
	end)
	services.DebugService.Register("sight", debugCommand)
	task.spawn(function()
		while true do
			task.wait(Config.Sighting.CheckSeconds)
			if Config.Sighting.Enabled then
				step()
			end
		end
	end)
end

return SightingService
