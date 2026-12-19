--!strict
-- Services/World/TaskLightService (Tiến, 15/12) · đèn phòng tắt theo bước task "Tắt đèn"
-- Map gắn tag DenTheoTask lên Model hoặc Part đèn, kèm Attribute TatKhiXongNode = "<NodeId>" (TaskNode công tắc).
--   Node đã xong (Active và Done): mọi Light bên trong về Brightness 0, phần Neon tối màu, AmTat = true
--   (WorldAudio im tiếng đèn ống). Task lùi bước hoặc node không được bốc: trả lại như lúc dựng map.
-- Chỉ đổi hình ảnh, không đổi vùng sáng logic (LightZone, LightingService.IsLit).
-- Không đụng Light.Enabled và Material vì LightingService dùng chúng cho mất điện và chập chờn:
-- đèn đã tắt theo task vẫn tối khi điện có lại hay khi chập chờn xong.
local CollectionService = game:GetService("CollectionService")

local LAMP_TAG = "DenTheoTask"
local NODE_TAG = "TaskNode"
local DARK_COLOR = Color3.fromRGB(45, 45, 45) -- màu phần Neon khi đèn tắt

local TaskLightService = {}

type Lamp = {
	inst: Instance,
	lights: { [Light]: number }, -- Light → Brightness lúc dựng map
	neon: { [BasePart]: Color3 }, -- Part Neon → Color lúc dựng map
}

local lampsByNode: { [string]: { Lamp } } = {}
local nodes: { [string]: Instance } = {}

local function makeLamp(inst: Instance): Lamp
	local lamp: Lamp = { inst = inst, lights = {}, neon = {} }
	local list = inst:GetDescendants()
	table.insert(list, inst)
	for _, d in list do
		if d:IsA("Light") then
			lamp.lights[d] = d.Brightness
		elseif d:IsA("BasePart") and d.Material == Enum.Material.Neon then
			lamp.neon[d] = d.Color
		end
	end
	return lamp
end

local function setOff(lamp: Lamp, off: boolean)
	for light, brightness in lamp.lights do
		light.Brightness = if off then 0 else brightness
	end
	for part, color in lamp.neon do
		part.Color = if off then DARK_COLOR else color
	end
	lamp.inst:SetAttribute("AmTat", if off then true else nil)
end

local function refresh(id: string)
	local node = nodes[id]
	local off = node ~= nil and node:GetAttribute("Active") == true and node:GetAttribute("Done") == true
	for _, lamp in lampsByNode[id] or {} do
		setOff(lamp, off)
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
