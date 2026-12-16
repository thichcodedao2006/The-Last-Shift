--!strict
-- Services/World/LightingService (cụm K2 Thế giới)
-- Ánh sáng chung cho mọi người chơi (Roadmap C5, World Contract mục Ánh sáng):
--   - IsLit(pos): vùng sáng logic từ tag LightZone, tách khỏi đèn hiển thị; khu bị cắt điện thì tính là tối.
--     Khu an toàn (tag SafeZone) luôn tính là sáng, kể cả khi mất điện (đèn ấm cố định, GDD 6.2).
--   - SetPower(zone, on): bật/tắt điện một khu (1–3) hoặc cả map (0). Tắt mọi Light bên trong đèn tag
--     PowerGrid và làm tối phần Neon; phát PowerChanged(zone, on); ghi NightState.PowerOut, DarkZone.
--   - Flicker(pos, radius, sec): đèn có tag trong bán kính chập chờn `sec` giây.
--   - Đèn tag FlickerLight tự chập chờn suốt đêm. Đèn không tag thì không bao giờ bị đụng tới
--     (đèn ấm khu an toàn luôn sáng).
-- PowerOut = có ít nhất một khu mất điện (sự kiện cúp điện chỉ cúp các khu đêm đó đi được);
-- DarkZone = khu duy nhất còn mất điện khi các khu khác đã có điện (0 nếu không).
-- Chưa làm: AddLight (pháo sáng, B8), SetRedLights (Intruder, D4).
-- Lệnh debug: /debug power <1|2|3|all> on|off · /debug flicker [bán kính] [giây] · /debug lit
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local LightingService = {}

LightingService.PowerChanged = Signal.new() :: Signal.Signal<number, boolean>

local ZONES = { 1, 2, 3 }
local LIT_ZONE_COLOR = Color3.fromRGB(255, 230, 120)
local DARK_ZONE_COLOR = Color3.fromRGB(80, 80, 160)

type Box = { cframe: CFrame, half: Vector3, zone: number }

type Lamp = {
	instance: Instance,
	zone: number?, -- nil = chưa tính; 0 = không biết khu: chỉ tắt khi cả map mất điện
	grid: boolean, -- có tag PowerGrid
	ambient: boolean, -- có tag FlickerLight
	lights: { [Light]: boolean }, -- Light -> Enabled lúc dựng map
	neon: { [BasePart]: Enum.Material }, -- phần bóng Neon -> Material gốc
	flickerUntil: number,
	shown: boolean?, -- trạng thái đang hiển thị (tránh ghi lại khi không đổi)
}

local services: { [string]: any } = {}
local nightState: Instance? = nil
local lightZones: { Box } = {}
local lamps: { [Instance]: Lamp } = {}
local powered: { [number]: boolean } = { [1] = true, [2] = true, [3] = true }

local function inside(box: Box, pos: Vector3): boolean
	local p = box.cframe:PointToObjectSpace(pos)
	return math.abs(p.X) <= box.half.X and math.abs(p.Y) <= box.half.Y and math.abs(p.Z) <= box.half.Z
end

local function allOff(): boolean
	for _, zone in ZONES do
		if powered[zone] then
			return false
		end
	end
	return true
end

local function zoneOn(zone: number): boolean
	if zone >= 1 and zone <= 3 then
		return powered[zone] == true
	end
	return not allOff()
end

-- Đèn

local function show(lamp: Lamp, on: boolean)
	if lamp.shown == on then
		return
	end
	lamp.shown = on
	for light, original in lamp.lights do
		light.Enabled = on and original
	end
	for part, material in lamp.neon do
		part.Material = if on then material else Enum.Material.SmoothPlastic
	end
end

-- Khu của đèn: Attribute Zone, không có thì tính theo vị trí (lúc cần, vì WorldService nạp vùng sau)
local function zoneOfLamp(lamp: Lamp): number
	local zone = lamp.zone
	if zone ~= nil then
		return zone
	end
	local instance = lamp.instance
	local pos = if instance:IsA("Model") then instance:GetPivot().Position
		elseif instance:IsA("BasePart") then instance.Position
		else nil
	local found = if pos then services.WorldService.ZoneOf(pos) else 0
	if found ~= 0 then
		lamp.zone = found -- 0 có thể do vùng chưa nạp: lần sau tính lại
	end
	return found
end

local function refresh(lamp: Lamp, now: number)
	local on = not lamp.grid or zoneOn(zoneOfLamp(lamp))
	if on and (lamp.ambient or now < lamp.flickerUntil) then
		on = math.random() < Config.Lighting.FlickerOnChance
	end
	show(lamp, on)
end

local function addLamp(instance: Instance)
	if lamps[instance] or not instance:IsDescendantOf(workspace) then
		return
	end
	if instance:IsA("Light") then
		warn(`[LightingService] Tag đèn gắn thẳng lên Light, cần gắn lên Part/Model chứa nó: {instance:GetFullName()}`)
		return
	end
	local lamp: Lamp = {
		instance = instance,
		zone = nil,
		grid = CollectionService:HasTag(instance, "PowerGrid"),
		ambient = CollectionService:HasTag(instance, "FlickerLight"),
		lights = {},
		neon = {},
		flickerUntil = 0,
		shown = nil,
	}
	local zone = instance:GetAttribute("Zone")
	if typeof(zone) == "number" then
		lamp.zone = zone
	end
	local function collect(object: Instance)
		if object:IsA("Light") then
			lamp.lights[object] = object.Enabled
		elseif object:IsA("BasePart") and object.Material == Enum.Material.Neon then
			lamp.neon[object] = object.Material
		end
	end
	collect(instance)
	for _, descendant in instance:GetDescendants() do
		collect(descendant)
	end
	lamps[instance] = lamp
end

local function refreshAll()
	local now = os.clock()
	for _, lamp in lamps do
		refresh(lamp, now)
	end
end

local function writeNightState()
	if nightState == nil then
		return
	end
	local off = {}
	for _, zone in ZONES do
		if not powered[zone] then
			table.insert(off, zone)
		end
	end
	nightState:SetAttribute("PowerOut", #off > 0)
	nightState:SetAttribute("DarkZone", if #off == 1 then off[1] else 0)
end

-- API

-- Điểm này có sáng không: khu an toàn luôn sáng; đường chính sáng khi có điện. Ngõ, trong tòa là tối.
function LightingService.IsLit(pos: Vector3): boolean
	if services.WorldService.IsSafe(pos) then
		return true
	end
	for _, box in lightZones do
		if inside(box, pos) and zoneOn(box.zone) then
			return true
		end
	end
	return false
end

-- Khu `zone` (1–3) đang có điện không
function LightingService.IsPowered(zone: number): boolean
	return powered[zone] == true
end

-- Bật/tắt điện khu `zone` (1–3); zone 0 là cả map
function LightingService.SetPower(zone: number, on: boolean)
	local targets = if zone == 0 then ZONES else { zone }
	local changed = false
	for _, z in targets do
		if powered[z] ~= nil and powered[z] ~= on then
			powered[z] = on
			changed = true
		end
	end
	if not changed then
		return
	end
	refreshAll()
	writeNightState()
	LightingService.PowerChanged:Fire(zone, on)
end

-- Đèn có tag trong bán kính chập chờn `sec` giây (khu đang mất điện thì vẫn tắt)
function LightingService.Flicker(pos: Vector3, radius: number, sec: number)
	local untilTime = os.clock() + sec
	for instance, lamp in lamps do
		local at = if instance:IsA("Model") then instance:GetPivot().Position
			elseif instance:IsA("BasePart") then instance.Position
			else nil
		if at and (at - pos).Magnitude <= radius then
			lamp.flickerUntil = math.max(lamp.flickerUntil, untilTime)
		end
	end
end

function LightingService.AddLight(pos: Vector3, radius: number, sec: number) end
function LightingService.SetRedLights(building: string, on: boolean) end

-- Lệnh debug

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function powerCommand(_p: Player, zoneText: string?, state: string?)
	local zone = if zoneText == "all" then 0 else tonumber(zoneText)
	if zone == nil or (state ~= "on" and state ~= "off") then
		print("[Debug] Dùng: /debug power <1|2|3|all> on|off")
	else
		LightingService.SetPower(zone, state == "on")
	end
	print(`[Debug] Điện: khu 1 {powered[1]}, khu 2 {powered[2]}, khu 3 {powered[3]}`)
end

local function flickerCommand(p: Player, radiusText: string?, secText: string?)
	local root = rootOf(p)
	if root then
		LightingService.Flicker(root.Position, tonumber(radiusText) or 30, tonumber(secText) or 3)
	end
end

local function litCommand(p: Player)
	local root = rootOf(p)
	if root == nil then
		return
	end
	local pos = root.Position
	local zone = services.WorldService.ZoneOf(pos)
	print(`[Debug] IsLit = {LightingService.IsLit(pos)} · khu an toàn: {services.WorldService.IsSafe(pos)} · khu {zone} · có điện: {zoneOn(zone)} · {#lightZones} LightZone`)
	for _, box in lightZones do
		if (box.cframe.Position - pos).Magnitude <= 80 then
			services.DebugDraw.Box("lightzone", box.cframe, box.half * 2,
				if zoneOn(box.zone) then LIT_ZONE_COLOR else DARK_ZONE_COLOR, 10)
		end
	end
end

function LightingService.Init(s: { [string]: any })
	services = s
end

function LightingService.Start()
	for _, part in CollectionService:GetTagged("LightZone") do
		local zone = part:GetAttribute("Zone")
		if part:IsA("BasePart") and typeof(zone) == "number" then
			table.insert(lightZones, { cframe = part.CFrame, half = part.Size / 2, zone = zone })
		else
			warn(`[LightingService] LightZone sai: {part:GetFullName()} (cần Part và Zone là số)`)
		end
	end
	for _, tag in { "PowerGrid", "FlickerLight" } do
		for _, instance in CollectionService:GetTagged(tag) do
			addLamp(instance)
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(function(instance)
			lamps[instance] = nil -- có thể vừa thêm tag thứ hai: đọc lại
			addLamp(instance)
			local lamp = lamps[instance]
			if lamp then
				refresh(lamp, os.clock())
			end
		end)
	end

	nightState = ReplicatedStorage:WaitForChild("NightState", 10)
	writeNightState()
	refreshAll()

	services.DebugService.Register("power", powerCommand)
	services.DebugService.Register("flicker", flickerCommand)
	services.DebugService.Register("lit", litCommand)

	-- Nhịp chập chờn: chỉ đụng tới đèn đang chập chờn hoặc vừa hết chập chờn
	local flickering: { [Lamp]: boolean } = {}
	task.spawn(function()
		while true do
			task.wait(Config.Lighting.FlickerStepSeconds)
			local now = os.clock()
			for _, lamp in lamps do
				if lamp.ambient or now < lamp.flickerUntil then
					flickering[lamp] = true
					refresh(lamp, now)
				elseif flickering[lamp] then
					flickering[lamp] = nil
					refresh(lamp, now)
				end
			end
		end
	end)
end

return LightingService
