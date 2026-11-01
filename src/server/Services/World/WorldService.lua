--!strict
-- Đọc vùng trên map theo World Contract (Zone, SafeZone) và ghi InSafeZone cho từng người chơi.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

type Box = { cframe: CFrame, half: Vector3, part: BasePart }
type ZoneBox = Box & { id: number }
type SafeBox = Box & { id: string, exit: boolean }

local WorldService = {}

local services: { [string]: any } = {}
local zones: { ZoneBox } = {}
local safes: { SafeBox } = {}

--Kiểm tra xem pos có nằm trong vùng box không (xét theo khối hộp)
local function inside(box: Box, pos: Vector3): boolean
	local p = box.cframe:PointToObjectSpace(pos)
	return math.abs(p.X) <= box.half.X and math.abs(p.Y) <= box.half.Y and math.abs(p.Z) <= box.half.Z
end

--Xác định các zones và các safe zones
local function determineZones()
	table.clear(zones)
	table.clear(safes)

	for _,zone in CollectionService.GetTagged("Zone") do
		local id = zone.GetAttribute("ZoneId")
		if zone:IsA("BasePart") and typeof(id) == "number" then
			table.insert(zones, { cframe = zone.CFrame, half = zone.Size / 2, part = zone, id = id })
		else
			warn(`[WorldService] Zone sai: {zone:GetFullName()} (cần Part và ZoneId là số)`)
		end

	for _, safezone in CollectionService:GetTagged("SafeZone") do
		local id = safezone:GetAttribute("SafeZoneId")
		if safezone:IsA("BasePart") and typeof(id) == "string" then
			table.insert(safes, {
				cframe = safezone.CFrame, half = safezone.Size / 2, part = safezone,
				id = id, exit = safezone:GetAttribute("Exit") == true,
			})
		else
			warn(`[WorldService] SafeZone sai: {safezone:GetFullName()} (cần Part + SafeZoneId chuỗi)`)
		end
	end
	end

-- Cập nhật attribute cho player đứng trong safe zone
local function updateSafeAttribute()
	for _, p in Players:GetPlayers() do
		local char = p.Character
		local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local safe = root ~= nil and WorldService.IsSafe(root.Position)
		if p:GetAttribute("InSafeZone") ~= safe then
			p:SetAttribute("InSafeZone", safe)
		end
	end
end


function WorldService.Init(s: { [string]: any })
	services = s
end

function WorldService.ZoneOf(pos: Vector3): number
	for _,z in zones do
		if inside(z, pos) then
			return z.id
		end
	end
	
	return 0
end

function WorldService.Tagged(tag: string): { Instance }
	return CollectionService:GetTagged(tag)
end

function WorldService.IsSafe(pos: Vector3): boolean
	for _,s in safes do
		if inside(s, pos) then
			return true
		end
	end
	
	return false
end

function WorldService.Start()
	determineZones()

	--Check lại map khi xóa tag hoặc gắn tag lúc game đang chạy
	for _, tag in { "Zone", "SafeZone" } do
		CollectionService:GetInstanceAddedSignal(tag):Connect(determineZones)
		CollectionService:GetInstanceRemovedSignal(tag):Connect(determineZones)
	end

	--Cập nhật safe attribute
	task.spawn(function()
		while true do
			updateSafeAttribute()
			task.wait(Config.World.SafeCheckSeconds)
		end
	end)
end

end

return WorldService