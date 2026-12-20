--!strict
-- Services/World/TaskLightService (Tiến, 15/12) · đèn phòng tắt theo bước task "Tắt đèn"
-- Map gắn tag DenTheoTask lên Model hoặc Part đèn, kèm Attribute TatKhiXongNode = "<NodeId>" (TaskNode công tắc).
--   Node được bốc, chưa xong (Active, chưa Done): đèn bật sáng rõ (Brightness × Config.Lighting.TaskLampOnBrightness,
--   Range × TaskLampOnRange) để phòng trông đang bật đèn, chờ người chơi tắt (Trường 20/12).
--   Node đã xong (Active và Done): mọi Light bên trong về Brightness 0, phần Neon tối màu, AmTat = true
--   (WorldAudio im tiếng đèn ống). Task lùi bước hoặc node không được bốc: trả lại như lúc dựng map.
-- Chỉ đổi hình ảnh, không đổi vùng sáng logic (LightZone, LightingService.IsLit).
-- Không đụng Light.Enabled và Material vì LightingService dùng chúng cho mất điện và chập chờn:
-- đèn đã tắt theo task vẫn tối khi điện có lại hay khi chập chờn xong.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local LAMP_TAG = "DenTheoTask"
local NODE_TAG = "TaskNode"
local DARK_COLOR = Color3.fromRGB(45, 45, 45) -- màu phần Neon khi đèn tắt

local TaskLightService = {}

type Lamp = {
	inst: Instance,
	lights: { [Light]: number }, -- Light → Brightness lúc dựng map
	ranges: { [Light]: number }, -- Light → Range lúc dựng map (Light có Range)
	neon: { [BasePart]: Color3 }, -- Part Neon → Color lúc dựng map
}

-- "Map": như lúc dựng map · "On": chờ tắt, sáng rõ · "Off": đã tắt
type Mode = "Map" | "On" | "Off"

local lampsByNode: { [string]: { Lamp } } = {}
local nodes: { [string]: Instance } = {}

local function makeLamp(inst: Instance): Lamp
	local lamp: Lamp = { inst = inst, lights = {}, ranges = {}, neon = {} }
	local list = inst:GetDescendants()
	table.insert(list, inst)
	for _, d in list do
		if d:IsA("Light") then
			lamp.lights[d] = d.Brightness
			if d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("SurfaceLight") then
				lamp.ranges[d] = d.Range
			end
		elseif d:IsA("BasePart") and d.Material == Enum.Material.Neon then
			lamp.neon[d] = d.Color
		end
	end
	return lamp
end

local function setMode(lamp: Lamp, mode: Mode)
	local off = mode == "Off"
	local boost = if mode == "On" then Config.Lighting.TaskLampOnBrightness else 1
	local reach = if mode == "On" then Config.Lighting.TaskLampOnRange else 1
	for light, brightness in lamp.lights do
		light.Brightness = if off then 0 else brightness * boost
	end
	for light, range in lamp.ranges do
		(light :: any).Range = math.min(range * reach, 60) -- Roblox giới hạn Range 60
	end
	for part, color in lamp.neon do
		part.Color = if off then DARK_COLOR else color
	end
	lamp.inst:SetAttribute("AmTat", if off then true else nil)
end

local function refresh(id: string)
	local node = nodes[id]
	local mode: Mode = "Map"
	if node ~= nil and node:GetAttribute("Active") == true then
		mode = if node:GetAttribute("Done") == true then "Off" else "On"
	end
	for _, lamp in lampsByNode[id] or {} do
		setMode(lamp, mode)
	end
end

function TaskLightService.Init(_services: { [string]: any }) end

function TaskLightService.Start()
	local count = 0
	for _, inst in CollectionService:GetTagged(LAMP_TAG) do
		local id = inst:GetAttribute("TatKhiXongNode")
		if not inst:IsDescendantOf(workspace) then
			continue
		elseif typeof(id) ~= "string" or id == "" then
			warn(`[TaskLightService] {inst:GetFullName()} có tag {LAMP_TAG} nhưng thiếu TatKhiXongNode`)
			continue
		end
		lampsByNode[id] = lampsByNode[id] or {}
		table.insert(lampsByNode[id], makeLamp(inst))
		count += 1
	end
	for _, node in CollectionService:GetTagged(NODE_TAG) do
		local id = node:GetAttribute("NodeId")
		if typeof(id) == "string" and lampsByNode[id] and node:IsDescendantOf(workspace) then
			nodes[id] = node
			for _, name in { "Active", "Done" } do
				node:GetAttributeChangedSignal(name):Connect(function()
					refresh(id)
				end)
			end
			refresh(id)
		end
	end
	for id in lampsByNode do
		if nodes[id] == nil then
			warn(`[TaskLightService] Không có node {id} cho đèn theo task`)
		end
	end
	print(`[TaskLightService] {count} đèn theo task`)
end

return TaskLightService
