--!strict
-- Controllers/Presentation/RollCallFx (cụm K7 Trình bày, phía client) · điểm danh Đêm 2 (EventDirector, 20/12)
-- Chỉ đọc Attribute:
--   NightState.RollCallBy có giá trị → loa báo (2D) và hiện vòng sáng ở từng ô điểm danh (chỉ máy mình thấy).
--   Ô (tag EventStation, Event = RollCall) có Occupant ≠ "" → vòng đổi sang màu "đã có người".
--   NightState.RollCallBy hết → xoá vòng.
-- Chữ trên màn hình nằm ở HUD/StartNotice.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Audio = require(script.Parent.Audio)

local RollCallFx = {}

local SOUND_ANNOUNCE = "Mot_LoaThongBao" -- tạm dùng chung loa của cúp điện

-- Thông số hình ảnh, không phải số cân bằng game
local LOOK = {
	FreeColor = Color3.fromRGB(255, 205, 80),
	TakenColor = Color3.fromRGB(110, 235, 130),
	RingTransparency = 0.35,
	BeamTransparency = 0.82,
	BeamHeight = 14, -- stud: cột sáng mờ để thấy ô từ xa
	RingScale = 0.9, -- vòng chiếm bấy nhiêu phần bề ngang ô
	FloorSearch = 30, -- stud: tìm sàn dưới ô trong khoảng này
}

type Marker = { slot: BasePart, ring: Part, beam: Part, conn: RBXScriptConnection }

local markers: { Marker } = {}

local function slots(): { BasePart }
	local list: { BasePart } = {}
	for _, slot in CollectionService:GetTagged("EventStation") do
		if slot:IsA("BasePart") and slot:IsDescendantOf(workspace) and slot:GetAttribute("Event") == "RollCall" then
			table.insert(list, slot)
		end
	end
	return list
end

local function floorUnder(slot: BasePart): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { slot }
	local top = slot.Position + Vector3.new(0, slot.Size.Y / 2, 0)
	local hit = workspace:Raycast(top, Vector3.new(0, -(slot.Size.Y + LOOK.FloorSearch), 0), params)
	return if hit then hit.Position.Y else slot.Position.Y - slot.Size.Y / 2
end

local function newPart(name: string, size: Vector3, cframe: CFrame, transparency: number): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = Enum.PartType.Cylinder
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Size = size
	part.CFrame = cframe
	part.Transparency = transparency
	return part
end

local function paint(marker: Marker)
	local occupant = marker.slot:GetAttribute("Occupant")
	local color = if type(occupant) == "string" and occupant ~= "" then LOOK.TakenColor else LOOK.FreeColor
	marker.ring.Color = color
	marker.beam.Color = color
end

local function clear()
	for _, marker in markers do
		marker.conn:Disconnect()
		marker.ring:Destroy()
		marker.beam:Destroy()
	end
	markers = {}
end

local function show()
	clear()
	for _, slot in slots() do
		local floor = floorUnder(slot)
		local width = math.min(slot.Size.X, slot.Size.Z) * LOOK.RingScale
		local base = CFrame.new(slot.Position.X, floor, slot.Position.Z)
		-- Cylinder dựng theo trục X: xoay 90° để nằm ngang trên sàn / dựng đứng thành cột
		local upright = CFrame.Angles(0, 0, math.rad(90))
		local ring = newPart("RollCallRing", Vector3.new(0.15, width, width), base * CFrame.new(0, 0.1, 0) * upright, LOOK.RingTransparency)
		local beam = newPart(
			"RollCallBeam",
			Vector3.new(LOOK.BeamHeight, width * 0.6, width * 0.6),
			base * CFrame.new(0, LOOK.BeamHeight / 2, 0) * upright,
			LOOK.BeamTransparency
		)
		ring.Parent = workspace
		beam.Parent = workspace
		local marker: Marker = { slot = slot, ring = ring, beam = beam, conn = nil :: any }
		marker.conn = slot:GetAttributeChangedSignal("Occupant"):Connect(function()
			paint(marker)
		end)
		paint(marker)
		table.insert(markers, marker)
	end
end

function RollCallFx.Start()
	local nightState = ReplicatedStorage:WaitForChild("NightState")
	local active = false
	local function refresh()
		local on = nightState:GetAttribute("RollCallBy") ~= nil
		if on == active then
			return
		end
		active = on
		if on then
			Audio.Play2D(SOUND_ANNOUNCE)
			show()
		else
			clear()
		end
	end
	nightState:GetAttributeChangedSignal("RollCallBy"):Connect(refresh)
	refresh()
end

return RollCallFx
