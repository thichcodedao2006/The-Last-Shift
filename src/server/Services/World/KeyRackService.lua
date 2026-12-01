--!strict
-- Services/World/KeyRackService (cụm Thế giới) · vật hiện, ẩn, kêu theo tiến độ task (30/11, bản 4 ngày 01/12)
-- Map gắn tag ChiaHienThi lên Part hoặc Model và MỘT trong năm kiểu Attribute:
--   ChiaCuaNode = "<NodeId>"
--       Chìa để lấy (chìa phòng trực 07 ở tủ 41, chìa phòng máy ở bảng tin Tây Hội trường).
--       Hiện khi node được bốc trong đêm (Active = true) và chưa ai lấy (Done ≠ true).
--       Không có task thì ẩn; task lùi bước (Done về false) thì hiện lại.
--   MatKhiXongNode = "<NodeId>"
--       Vật bị lấy đi (micro sân khấu Hội trường). Luôn hiện, chỉ ẩn khi node đã làm xong (Active và Done).
--   ImKhiXongNode = "<NodeId>"
--       Vật có âm lặp (HopCauChi Hội trường, AmLap trong WorldAudio). Node xong thì ghi AmTat = true lên vật,
--       client tắt âm; task lùi bước thì xoá AmTat. Vật không bị ẩn.
--   ChayKhiDangLamNode = "<NodeId>"
--       Vật chỉ "chạy" khi node đang chờ làm (Active và chưa Done), vd vòi rỉ của task Khoá vòi:
--       đang chờ thì xoá AmTat (âm AmLap kêu) và bật mọi ParticleEmitter bên trong (nước nhỏ giọt);
--       không có task hoặc đã xong thì AmTat = true và tắt ParticleEmitter.
--   ChiaTreoNode = "<NodeId>", ChiaTreoSo = 1..n
--       Chỗ treo chìa xe (node ThuChiaXe_41_B2_1, MG4). Mỗi chìa treo xong được ghi lên node TienDoPhan ("3,1",
--       theo thứ tự treo); chìa thứ k chiếm chỗ ChiaTreoSo = k, tô màu thẻ chìa (Config.Task.KeyColors).
--       Bước xong mà chưa nhận được phần nào (lệnh debug) thì hiện đủ.
-- Ẩn = mọi BasePart, Decal, Texture trong vật trong suốt; ParticleEmitter và đèn tắt. Vật không chắn tia nhìn (CanQuery).
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local DISPLAY_TAG = "ChiaHienThi"
local NODE_TAG = "TaskNode"

local KeyRackService = {}

type Display = { inst: Instance, visuals: { Instance } } -- visuals: BasePart, Decal, Texture
type Slot = { display: Display, index: number }

local takeKeys: { [string]: { Display } } = {} -- NodeId → chìa để lấy
local goneItems: { [string]: { Display } } = {} -- NodeId → vật mất khi xong
local muteItems: { [string]: { Instance } } = {} -- NodeId → vật im khi xong
local runItems: { [string]: { Instance } } = {} -- NodeId → vật chạy khi đang chờ làm
local hangSlots: { [string]: { Slot } } = {} -- NodeId → chỗ treo, xếp theo ChiaTreoSo
local nodes: { [string]: Instance } = {} -- NodeId → node
local baseTransparency: { [Instance]: number } = {} -- độ trong suốt gốc trong Studio

local function makeDisplay(inst: Instance): Display
	local visuals: { Instance } = {}
	local list: { Instance } = inst:GetDescendants()
	table.insert(list, inst)
	for _, d in list do
		if d:IsA("BasePart") then
			d.CanQuery = false -- không chắn tia nhìn tới node task
			baseTransparency[d] = d.Transparency
			table.insert(visuals, d)
		elseif d:IsA("Decal") then -- Texture kế thừa Decal
			baseTransparency[d] = d.Transparency
			table.insert(visuals, d)
		end
	end
	return { inst = inst, visuals = visuals }
end

local function setEmitters(inst: Instance, on: boolean)
	for _, d in inst:GetDescendants() do
		if d:IsA("ParticleEmitter") then
			d.Enabled = on
		end
	end
end

local function setShown(display: Display, shown: boolean, color: Color3?)
	for _, v in display.visuals do
		local base = baseTransparency[v] or 0
		if v:IsA("BasePart") then
			v.Transparency = if shown then base else 1
			if color then
				v.Color = color
			end
		elseif v:IsA("Decal") then
			v.Transparency = if shown then base else 1
		end
	end
	for _, d in display.inst:GetDescendants() do
		if d:IsA("ParticleEmitter") or d:IsA("Light") then
			d.Enabled = shown
		end
	end
end

-- Các phần đã báo xong, theo thứ tự báo
local function partsOf(node: Instance): { number }
	local list: { number } = {}
	local value = node:GetAttribute("TienDoPhan")
	if typeof(value) == "string" then
		for _, s in string.split(value, ",") do
			local n = tonumber(s)
			if n and not table.find(list, n) then
				table.insert(list, n)
			end
		end
	end
	return list
end

local function colorOf(n: number): Color3
	local colors = Config.Task.KeyColors
	return colors[(n - 1) % #colors + 1]
end

local function refresh(id: string)
	local node = nodes[id]
	local active = node ~= nil and node:GetAttribute("Active") == true
	local done = node ~= nil and node:GetAttribute("Done") == true

	for _, display in takeKeys[id] or {} do
		setShown(display, active and not done)
	end
	for _, display in goneItems[id] or {} do
		setShown(display, not (active and done))
	end
	for _, inst in muteItems[id] or {} do
		inst:SetAttribute("AmTat", if active and done then true else nil)
	end
	for _, inst in runItems[id] or {} do
		local running = active and not done
		inst:SetAttribute("AmTat", if running then nil else true)
		setEmitters(inst, running)
	end

	local slots = hangSlots[id]
	if slots then
		local hung: { number } = if active and node then partsOf(node) else {}
		if active and done and #hung == 0 then
			for n = 1, #slots do
				table.insert(hung, n)
			end
		end
		for i, slot in slots do
			local n = hung[i]
			setShown(slot.display, n ~= nil, if n then colorOf(n) else nil)
		end
	end
end

local function add(map: { [string]: { Display } }, id: string, display: Display)
	map[id] = map[id] or {}
	table.insert(map[id], display)
end

local function addRaw(map: { [string]: { Instance } }, id: string, inst: Instance)
	map[id] = map[id] or {}
	table.insert(map[id], inst)
end

local function addDisplay(inst: Instance)
	if not inst:IsA("BasePart") and not inst:IsA("Model") then
		warn(`[KeyRackService] {inst:GetFullName()} gắn tag {DISPLAY_TAG} nhưng không phải Part hay Model, bỏ qua`)
		return
	end
	-- Hai kiểu chỉ đổi âm và hiệu ứng, không đụng tới hình
	local mute = inst:GetAttribute("ImKhiXongNode")
	if typeof(mute) == "string" and mute ~= "" then
		addRaw(muteItems, mute, inst)
		return
	end
	local run = inst:GetAttribute("ChayKhiDangLamNode")
	if typeof(run) == "string" and run ~= "" then
		addRaw(runItems, run, inst)
		inst:SetAttribute("AmTat", true) -- chưa biết node: im cho tới lần refresh đầu
		setEmitters(inst, false)
		return
	end
	local take = inst:GetAttribute("ChiaCuaNode")
	local gone = inst:GetAttribute("MatKhiXongNode")
	local hang = inst:GetAttribute("ChiaTreoNode")
	local display = makeDisplay(inst)
	if typeof(take) == "string" and take ~= "" then
		add(takeKeys, take, display)
		setShown(display, false)
	elseif typeof(gone) == "string" and gone ~= "" then
		add(goneItems, gone, display) -- giữ nguyên như Studio cho tới khi node xong
	elseif typeof(hang) == "string" and hang ~= "" then
		local index = inst:GetAttribute("ChiaTreoSo")
		hangSlots[hang] = hangSlots[hang] or {}
		table.insert(hangSlots[hang], { display = display, index = if typeof(index) == "number" then index else 99 })
		setShown(display, false)
	else
		warn(`[KeyRackService] {inst:GetFullName()} thiếu Attribute kiểu vật (xem đầu file)`)
	end
end

local function watch(node: Instance)
	local id = node:GetAttribute("NodeId")
	if typeof(id) ~= "string" then
		return
	end
	if takeKeys[id] == nil and goneItems[id] == nil and muteItems[id] == nil and runItems[id] == nil and hangSlots[id] == nil then
		return
	end
	nodes[id] = node
	for _, name in { "Active", "Done", "TienDoPhan" } do
		node:GetAttributeChangedSignal(name):Connect(function()
			refresh(id)
		end)
	end
	refresh(id)
end

local function warnMissing(map: { [string]: any })
	for id in map do
		if nodes[id] == nil then
			warn(`[KeyRackService] Không có node {id} cho vật theo task`)
		end
	end
end

function KeyRackService.Start()
	local count = 0
	for _, inst in CollectionService:GetTagged(DISPLAY_TAG) do
		if inst:IsDescendantOf(workspace) then
			addDisplay(inst)
			count += 1
		end
	end
	for _, slots in hangSlots do
		table.sort(slots, function(a, b)
			return a.index < b.index
		end)
	end
	for _, node in CollectionService:GetTagged(NODE_TAG) do
		watch(node)
	end
	warnMissing(takeKeys)
	warnMissing(goneItems)
	warnMissing(muteItems)
	warnMissing(runItems)
	warnMissing(hangSlots)
	print(`[KeyRackService] {count} vật theo task`)
end

return KeyRackService