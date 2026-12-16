--!strict
-- Services/World/TvService (Thành 16/12) · TV chiếu nhiễu sọc, giữ E để tắt / bật
--   TV: BasePart tên "TV" trong Workspace (mesh TV ở căng tin 33, nhà công vụ 31, giảng đường mẫu V2…).
--   Server gắn tag TvManHinh cho từng TV và Attribute TvOn (true: đang chiếu). Client
--   (Controllers/Presentation/TvScreens) vẽ nhiễu sọc đen trắng ở mặt trước TV khi TvOn.
--   Giữ E vào TV: đổi TvOn; tắt thì đặt Attribute AmTat = true trên vật đang kêu tiếng TV (part TV và Model chứa nó
--   có tên trong AudioDefs.Objects, vd TiVi) để WorldAudio thôi phát tiếng rè; bật lại thì kêu lại.
-- Lệnh debug: /debug tv (in trạng thái) · /debug tv on | off (bật / tắt mọi TV)
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AudioDefs = require(ReplicatedStorage.Shared.Defs.AudioDefs)

local TvService = {}

local TAG = "TvManHinh"
local TV_NAME = "TV"
local HOLD_SECONDS = 0.4

local services: { [string]: any } = {}

local function isTv(inst: Instance): boolean
	return inst:IsA("BasePart") and inst.Name == TV_NAME and inst:IsDescendantOf(workspace)
end

-- Vật WorldAudio có thể đang phát tiếng TV: chính part TV và các Model chứa nó có tên trong AudioDefs.Objects
local function soundOwners(tv: BasePart): { Instance }
	local list: { Instance } = { tv }
	local node = tv.Parent
	while node and node ~= workspace do
		if AudioDefs.Objects[node.Name] ~= nil or node:GetAttribute("AmLap") ~= nil then
			table.insert(list, node)
		end
		node = node.Parent
	end
	return list
end

local function textOf(on: boolean): string
	return if on then "Turn off TV" else "Turn on TV"
end

local function setOn(tv: BasePart, on: boolean)
	tv:SetAttribute("TvOn", on)
	for _, owner in soundOwners(tv) do
		owner:SetAttribute("AmTat", if on then nil else true)
	end
	if tv:GetAttribute("InteractId") ~= nil then
		tv:SetAttribute("InteractText", textOf(on))
	end
end

local function addTv(inst: Instance)
	if not isTv(inst) or CollectionService:HasTag(inst, TAG) then
		return
	end
	setOn(inst :: BasePart, true)
	CollectionService:AddTag(inst, TAG)
end

local function allTvs(): { BasePart }
	local list: { BasePart } = {}
	for _, inst in CollectionService:GetTagged(TAG) do
		if inst:IsA("BasePart") and inst:IsDescendantOf(workspace) then
			table.insert(list, inst)
		end
	end
	return list
end

local function debugCommand(_p: Player, arg: string?)
	if arg == "on" or arg == "off" then
		for _, tv in allTvs() do
			setOn(tv, arg == "on")
		end
	end
	local on = 0
	local list = allTvs()
	for _, tv in list do
		if tv:GetAttribute("TvOn") ~= false then
			on += 1
		end
	end
	print(`[Debug] TV: {on}/{#list} đang chiếu`)
end

function TvService.Init(s: { [string]: any })
	services = s
end

function TvService.Start()
	services.InteractionService.Register(TAG, {
		HoldSeconds = HOLD_SECONDS,
		States = { "Alive" },
		Text = function(target: Instance): string
			return textOf(target:GetAttribute("TvOn") ~= false)
		end,
		OnComplete = function(_p: Player, target: Instance)
			if target:IsA("BasePart") then
				setOn(target, target:GetAttribute("TvOn") == false)
			end
		end,
	})
	for _, inst in workspace:GetDescendants() do
		addTv(inst)
	end
	workspace.DescendantAdded:Connect(addTv)
	if services.DebugService then
		services.DebugService.Register("tv", debugCommand)
	end
	print(`[TvService] {#allTvs()} TV chiếu nhiễu`)
end

return TvService
