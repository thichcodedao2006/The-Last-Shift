--!strict
-- Services/Night/BossService (Nam) · trận boss Shade ở sảnh boss riêng (Workspace.KhuBoss, gấp đôi kho 27)
-- Luật (Nam chốt 17/12, dựa trên bản thiết kế của Sang):
--   - Trường gọi BossService.Start(players) sau khi tập hợp. Cả nhóm được đưa tới cửa Bắc sảnh boss.
--   - Cả nhóm phải mang đủ tổng Config.Boss.UniformsNeed[số người] bộ quân trang (giữ E nhặt, Tiến 29/12). Gói không
--     gắn tên: ai nhặt cũng được, mỗi người mang tối đa MaxCarry. Trong map luôn dư ExtraOnFloor bộ. Tốc độ người chơi trong trận theo số bộ đang mang
--     (Config.Boss.CarrySpeed, MovementService.AddSpeed: đi lẫn chạy).
--   - Bị gục (Shade bắt hoặc đồ bị ám hù) thì rơi DropOnDown bộ tại chỗ, số còn lại về điểm cũ (góp ý 20/12).
--   - Cả nhóm đủ bộ VÀ cùng lúc có Config.Boss.ZonesToWin vùng sáng (góp ý 20/12): 2 cổng (Bắc, Nam) mở.
--   - Qua cổng là phòng an toàn (Tiến 30/12): ai bước ra thì người đó thoát luôn (Attribute BossOut), Shade không vào
--     được, người đã ra không quay lại sảnh được. Người còn trong sảnh chơi tiếp. Mọi người ra hết, hoặc hết giờ mà có
--     ít nhất một người đã ra, thì thắng; chỉ người đã ra tính là sống sót (BossService.Escaped).
--   - Hết Config.Boss.FightSeconds mà chưa ai ra: thua lượt. Được đánh lại Config.Boss.MaxAttempts - 1 lần (về cửa, sanity như lúc
--     vào trận, quân trang, đèn, cổng, đồ bị ám đặt lại). Hết lượt thì thua.
--   - Hết sanity là chết thật (Tiến 30/12): người đó rời trận, rơi quân trang, số bộ và số vùng cần tính lại theo số người
--     còn lại. Không còn ai thì thua luôn, không đánh lại. Vào trận mà sanity dưới Config.Boss.StartSanity thì được nâng
--     lên mức đó.
--   - Shade: quái MonsterAI loại "Shade_<nấc>" (Config.Shade_<nấc>), hành vi riêng qua
--     MonsterAI.SetBehavior: chỉ lượn ở điểm tối, không dí người đứng trong sáng; đứng trúng chỗ sáng thì nhảy ra điểm
--     tối gần nhất. Mạnh dần:
--       · Nấc theo tiến độ mở cổng (Tiến 30/12): nửa là số bộ cả nhóm đang mang, nửa là số vùng đang sáng. Càng gần mở
--         cổng thì Shade càng nhanh, nhìn càng xa, ăn đèn nhanh hơn, thêm đồ bị ám (các bảng theo nấc
--         trong Config.Boss). Mất bộ hay mất đèn thì xuống nấc (đổi sang loại quái nấc mới tại chỗ).
--       · Ăn đèn: Shade đứng ở mép vùng sáng của một đèn (không phải đèn cửa) ShadeEatSeconds thì đèn chập rồi tắt
--         (bật lại được ở cầu dao).
--       · Nghe tiếng nhặt: nhặt quân trang phát tiếng ồn PickNoise (NoiseService), Shade tới xem.
--       · Đèn pin: đang bật đèn pin ở chỗ tối thì Shade thấy từ xa (FlashlightBaitRange) và dí ngay; Shade lại gần
--         thì đèn pin chập chờn; rọi thẳng vào Shade BeamSeconds thì Shade khựng BeamStunSeconds nhưng mất sanity,
--         hết khựng Shade lao vào người đó. Đợt cắt đèn làm đèn pin cả nhóm chập vài giây.
--       · Cổng mở: Shade lên nấc cuối (Shade_3), không sợ sáng nữa, dí như quái thường (tìm đường, tường che tầm
--         nhìn); vẫn bị đèn pin làm khựng.
--   - Đồ bị ám: mỗi lượt chọn sẵn các cụm đồ (Model có Attribute BossHauntable), nấc k thì Config.Boss.HauntCount[k + 1]
--     cụm đầu mới hoạt động. Người chơi NHÌN vào
--     cụm đó (trong HauntViewRange stud, lệch hướng nhìn tối đa HauntLookAngle độ, không bị che; hướng nhìn lấy từ
--     FlashlightService.Look như gương bị ám của ScareService) thì nó rung lắc kèm tiếng lạch cạch (không thông báo).
--     Nhìn đi chỗ khác thì thôi rung. Cứ nhìn liên tục HauntSeconds thì ma nữ (ScareFx "Door", chỉ máy người đó) lao ra
--     từ cụm đồ vào mặt, xong thì người đó gục tại chỗ. Mỗi cụm hù 1 lần mỗi lượt.
--   - Đèn: nguồn sáng ẩn có Attribute BossLamp, nằm ngay trên cầu dao của nó. "Cua" (gần cửa Bắc) luôn sáng; mỗi đèn
--     khác là một vùng có thanh tiến độ (Attribute BossCharge 0–1 trên cầu dao BossSwitch): giữ E vặn thì lên, thả thì
--     giữ nguyên, từ ZoneLitAt thì sáng luôn. Cắt đèn theo đợt: báo trước, tắt, khoá cầu dao, hết CutOffSeconds thì
--     tự sáng lại (thanh giữ nguyên). Bị Shade ăn thì phải vặn lại từ đầu. Vùng sáng tự tính ở đây
--     (IsLit), vì LightingService chỉ đọc tag LightZone lúc khởi động.
-- Kết thúc: BossService.Ended:Fire(won, reason) với reason "Done" | "Timeout" | "AllDead" | "NoPlayers" | "Stopped".
-- HUD đọc Attribute của ReplicatedStorage.BossState và BossIn, BossCarry trên Player.
-- Lệnh debug (Studio): /debug boss start | win | lose | stop | fill (mình mang đủ phần còn thiếu, tối đa MaxCarry) | lights (vặn đầy mọi vùng)
local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local LOOT_TAG = "BossLoot"
local SWITCH_TAG = "BossSwitch"
local SHADE_TEMPLATE = "Shade" -- ServerStorage/Monsters/Shade: model mẫu, clone thành Shade_0..Shade_3
local DOOR_LAMP = "Cua"
local SPEED_ID = "boss_carry"
local LAMP_OFF_COLOR = Color3.fromRGB(40, 38, 34)
local LAMP_CUT_COLOR = Color3.fromRGB(110, 24, 20)
local LOOT_COLOR = Color3.fromRGB(40, 95, 185)
local LOOT_TEMPLATE_FOLDER = "BossLootMau" -- ServerStorage/BossLootMau: các mẫu gói quân trang
-- Cổng mở: cửa chắn ẩn đi nhưng vẫn chặn nhóm BLOCKED_GROUP (Shade, người đã thoát); người chơi thường đi qua được.
-- Pathfinding vẫn coi cửa chắn là vật cản nên Shade không tìm đường ra ngoài
local GATE_GROUP = "BossGate"
local BLOCKED_GROUP = "BossBlocked"
local GATE_LEAF = { TamCanh = true, Nep = true, TayNam = true, GiangCheo = true } -- phần cánh cửa ẩn đi khi mở cổng

local B = Config.Boss

local BossService = {}

-- won, reason
BossService.Ended = Signal.new() :: Signal.Signal<boolean, string>

type Lamp = {
	id: string,
	part: BasePart,
	light: Light?,
	color: Color3,
	switch: BasePart?,
	on: boolean,
	warnUntil: number?, -- giờ server đèn bị cắt (đang báo trước)
	lockUntil: number?, -- giờ server có điện lại (đang bị cắt)
	charge: number, -- thanh tiến độ vùng 0–1 (góp ý 20/12)
	eatSince: number?, -- Shade bắt đầu đứng ở mép vùng sáng của đèn này
	eatOffAt: number?, -- đang chập vì bị Shade ăn: tắt lúc này
}
type Cut = { warnAt: number, done: boolean }
type Haunt = {
	model: Model,
	pivot: CFrame,
	center: Vector3,
	radius: number, -- nửa đường chéo hộp bao: vật to thì nhìn lệch tâm một chút vẫn tính là nhìn vào
	sound: Sound?,
	armed: boolean,
	who: Player?, -- người đang nhìn (cụm đồ đang rung)
	since: number,
}
-- block: cửa chắn (Moc/ChanCua_*), hiện khi cổng đóng, ẩn khi mở; leaves: phần cánh cửa của model cửa (nếu có)
type Gate = { id: string, exit: BasePart, block: BasePart?, blockT: number, leaves: { { part: BasePart, t: number, c: boolean } } }

local services: { [string]: any } = {}
local ready = false
local state: Folder
local arena: Model? = nil
local floorY = 0
local lamps: { [string]: Lamp } = {}
local darkPoints: { Vector3 } = {}
local lootPoints: { BasePart } = {}
local lootFolder: Folder? = nil
local hauntables: { Model } = {}
local haunts: { Haunt } = {}
local gates: { Gate } = {}

local fighting = false
local token = 0 -- tăng mỗi lượt / mỗi lần dừng: vòng lặp và task.delay cũ tự thoát
local roster: { Player } = {}
local inFight: { [Player]: boolean } = {} -- đang ở trong sảnh; người đã thoát qua cổng thì không còn
local escaped: { [Player]: boolean } = {} -- đã qua cổng trong lượt này
local carry: { [Player]: number } = {}
local carriedFrom: { [Player]: { string } } = {} -- điểm gốc (Attribute Point) của các bộ đang mang
local sanityAtStart: { [Player]: number } = {}
local attempt = 0
local need = 0
local fightStart = 0
local endsAt = 0
local escapeOpen = false
local cuts: { Cut } = {}
local shade: Model? = nil
local shadeKind = "Shade_0"
local phase = 0 -- nấc Shade trong lượt: 0, 1, 2 (theo số bộ đang mang); cổng mở là nấc 3
local stunUntil = 0 -- Shade đang khựng (đèn pin) tới mốc này (os.clock)
local beamTime: { [Player]: number } = {} -- giây đã rọi đèn pin liên tục vào Shade
local beamReadyAt: { [Player]: number } = {}
local baitReadyAt: { [Player]: number } = {}
local flickReadyAt: { [Player]: number } = {}
local cutFlickAt = 0
local crankAt: { [string]: number } = {} -- đèn → os.clock() lần cuối có người đang giữ E vặn

local function now(): number
	return workspace:GetServerTimeNow()
end

local function byCount(list: { number }): number
	return list[math.clamp(#roster, 1, #list)]
end

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local scareHoldToken = 0 -- tăng mỗi lần placeForScare neo gốc Shade; lần cũ hết giờ thì không gỡ neo của lần mới

-- Hù từ xa (Nam 20/12): lúc bắt, đặt Shade cách người đúng ShadeScareRange (lùi ra nếu đang gần hơn, không lùi
-- xuyên tường), quay mặt về người đó. Clip Hù lao ~8,7 stud nên mặt Shade dừng ngay trước mắt người bị bắt
local function placeForScare(model: Model, p: Player)
	local root = model:FindFirstChild("HumanoidRootPart")
	local target = rootOf(p)
	if root == nil or not root:IsA("BasePart") or target == nil then
		return
	end
	local here = root.Position
	local offset = flat(here) - flat(target.Position)
	local current = offset.Magnitude
	if current < 0.05 then
		return
	end
	local dir = offset.Unit
	local want = Config.Boss.ShadeScareRange
	if current < want then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { model, p.Character :: Instance }
		local from = Vector3.new(target.Position.X, here.Y, target.Position.Z)
		local hit = workspace:Raycast(from, dir * want, params)
		if hit then
			want = math.max(current, (hit.Position - from).Magnitude - 1.5)
		end
	else
		want = current
	end
	local pos = Vector3.new(target.Position.X, here.Y, target.Position.Z) + dir * want
	-- (21/12) Neo gốc Shade suốt cảnh hù: vị trí/hướng vừa đặt đi sang máy người chơi theo đường thuộc tính, tới TRƯỚC
	-- Fx "Caught" (không như vật lý thường, lag thì tới sau), và không bị Humanoid xoay lệch giữa chừng. Clip Hù lao
	-- theo hướng gốc Shade, CatchCamera khoá camera theo đúng hướng đó.
	local wasAnchored = root.Anchored
	root.Anchored = true
	root.CFrame = CFrame.lookAt(pos, Vector3.new(target.Position.X, here.Y, target.Position.Z))
	root.AssemblyLinearVelocity = Vector3.zero
	if not wasAnchored then
		scareHoldToken += 1
		local my = scareHoldToken
		task.delay(Config.Monster.CatchScareSeconds, function()
			-- Lần hù sau đã giữ neo thì để yên
			if my == scareHoldToken and root.Parent then
				root.Anchored = false
				-- Neo xong thì quyền vật lý về tự động: trả lại cho server như MonsterAI đặt lúc sinh quái
				pcall(function()
					root:SetNetworkOwner(nil)
				end)
			end
		end)
	end
end

-- Loại quái Shade theo nấc (Config.Shade_<nấc>)
local function kindFor(level: number): string
	return `Shade_{level}`
end

local function held(): number
	local n = 0
	for _, p in roster do
		n += carry[p] or 0
	end
	return n
end

-- Vùng sáng

function BossService.IsLit(pos: Vector3): boolean
	for _, lamp in lamps do
		if lamp.on and (flat(lamp.part.Position) - flat(pos)).Magnitude < B.LightRadius then
			return true
		end
	end
	return false
end

-- Đoạn thẳng a → b có đi qua vùng sáng không (lấy mẫu mỗi 3 stud)
local function crossesLight(a: Vector3, b: Vector3): boolean
	local steps = math.max(1, math.ceil((b - a).Magnitude / 3))
	for i = 0, steps do
		if BossService.IsLit(a:Lerp(b, i / steps)) then
			return true
		end
	end
	return false
end

local function nearestDark(pos: Vector3): Vector3?
	local best, bestDistance = nil, math.huge
	for _, point in darkPoints do
		if not BossService.IsLit(point) then
			local d = (point - pos).Magnitude
			if d < bestDistance then
				best, bestDistance = point, d
			end
		end
	end
	return best
end

-- Dựng sảnh boss (lần gọi Start đầu tiên)

local function findArena(): Model
	local found = workspace:FindFirstChild("KhuBoss")
	assert(found and found:IsA("Model"), "[BossService] Thiếu Workspace.KhuBoss")
	return found
end

local function structureOf(model: Model): Instance
	local sanh = model:FindFirstChild("Sanh")
	assert(sanh, "[BossService] Thiếu KhuBoss.Sanh")
	return sanh
end

local function scanDarkPoints(model: Model)
	local sanh = structureOf(model)
	local floor = sanh:FindFirstChild("San")
	assert(floor and floor:IsA("BasePart"), "[BossService] Thiếu sàn KhuBoss.Sanh.San")
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { sanh }
	floorY = floor.Position.Y + floor.Size.Y / 2
	local half = floor.Size / 2 - Vector3.new(4, 0, 4)
	local spacing = B.DarkPointSpacing
	table.clear(darkPoints)
	for x = -half.X, half.X, spacing do
		for z = -half.Z, half.Z, spacing do
			local pos = Vector3.new(floor.Position.X + x, floorY + 3, floor.Position.Z + z)
			local blocked = false
			for _, part in workspace:GetPartBoundsInBox(CFrame.new(pos), Vector3.new(4, 5, 4), params) do
				if part.CanCollide and part ~= floor then
					blocked = true
					break
				end
			end
			if not blocked then
				table.insert(darkPoints, pos)
			end
		end
	end
	print(`[BossService] {#darkPoints} điểm lượn cho Shade`)
end

local function setupLamps(model: Model)
	for _, part in model:GetDescendants() do
		local id = part:GetAttribute("BossLamp")
		if typeof(id) == "string" and part:IsA("BasePart") then
			lamps[id] = {
				id = id,
				part = part,
				light = part:FindFirstChildWhichIsA("Light"),
				color = part.Color,
				switch = nil,
				on = true,
				warnUntil = nil,
				lockUntil = nil,
				charge = 0,
			}
		end
	end
	assert(lamps[DOOR_LAMP], "[BossService] Thiếu đèn cửa (BossLamp = Cua)")
	for _, part in model:GetDescendants() do
		local id = part:GetAttribute("BossSwitch")
		if typeof(id) == "string" and part:IsA("BasePart") and lamps[id] then
			lamps[id].switch = part
			CollectionService:AddTag(part, SWITCH_TAG) -- InteractionService.Register(SWITCH_TAG) biến nó thành vật giữ E
		end
	end
end

local function setupGates(model: Model)
	local exits: { [string]: BasePart } = {}
	local blocks: { [string]: BasePart } = {}
	local doors: { [string]: Instance } = {}
	for _, d in model:GetDescendants() do
		local exit = d:GetAttribute("BossExit")
		local block = d:GetAttribute("BossGateBlock")
		local gate = d:GetAttribute("BossGate")
		if typeof(exit) == "string" and d:IsA("BasePart") then
			exits[exit] = d
		elseif typeof(block) == "string" and d:IsA("BasePart") then
			blocks[block] = d
		elseif typeof(gate) == "string" then
			doors[gate] = d
		end
	end
	for id, exit in exits do
		local leaves = {}
		local door = doors[id]
		if door then
			for _, part in door:GetDescendants() do
				if part:IsA("BasePart") and GATE_LEAF[part.Name] then
					table.insert(leaves, { part = part, t = part.Transparency, c = part.CanCollide })
				end
			end
		end
		local block = blocks[id]
		table.insert(gates, { id = id, exit = exit, block = block, blockT = if block then block.Transparency else 1, leaves = leaves })
	end
	assert(#gates >= 1, "[BossService] Thiếu vùng thoát (Attribute BossExit)")
end

local function setupGroups()
	for _, name in { GATE_GROUP, BLOCKED_GROUP } do
		if not PhysicsService:IsCollisionGroupRegistered(name) then
			PhysicsService:RegisterCollisionGroup(name)
		end
	end
	for _, group in PhysicsService:GetRegisteredCollisionGroups() do
		PhysicsService:CollisionGroupSetCollidable(GATE_GROUP, group.name, group.name == BLOCKED_GROUP)
		if group.name ~= GATE_GROUP then
			-- va chạm với mọi thứ khác y như nhóm Default
			PhysicsService:CollisionGroupSetCollidable(
				BLOCKED_GROUP,
				group.name,
				PhysicsService:CollisionGroupsAreCollidable("Default", if group.name == BLOCKED_GROUP then "Default" else group.name)
			)
		end
	end
end

local function setGroup(model: Instance, group: string)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = group
		end
	end
end

local function setGatesOpen(open: boolean)
	for _, gate in gates do
		if gate.block then
			gate.block.CanCollide = true
			gate.block.CollisionGroup = if open then GATE_GROUP else "Default"
			gate.block.Transparency = if open then 1 else gate.blockT
		end
		for _, leaf in gate.leaves do
			leaf.part.Transparency = if open then 1 else leaf.t
			leaf.part.CanCollide = if open then false else leaf.c
		end
	end
end

local function paint(lamp: Lamp, blinkOff: boolean?)
	local lit = lamp.on and not blinkOff
	if lamp.light then
		lamp.light.Enabled = lit
	end
	lamp.part.Material = if lit then Enum.Material.Neon else Enum.Material.SmoothPlastic
	lamp.part.Color = if lamp.lockUntil then LAMP_CUT_COLOR elseif lit then lamp.color else LAMP_OFF_COLOR
end

local function ensureShadeKind(kind: string)
	local folder = ServerStorage:FindFirstChild("Monsters")
	assert(folder, "[BossService] Thiếu ServerStorage.Monsters")
	local existing = folder:FindFirstChild(kind)
	if existing then
		setGroup(existing, BLOCKED_GROUP)
		return
	end
	local template = folder:FindFirstChild(SHADE_TEMPLATE)
	assert(template and template:IsA("Model"), `[BossService] Thiếu model mẫu ServerStorage.Monsters.{SHADE_TEMPLATE}`)
	local copy = template:Clone()
	copy.Name = kind
	setGroup(copy, BLOCKED_GROUP)
	copy.Parent = folder
end

-- Tốc độ theo số bộ đang mang (trong trận, kể cả 0 bộ); hết trận thì gỡ
local function applySpeed(p: Player)
	local n = carry[p] or 0
	local active = fighting and inFight[p] == true
	local mult = B.CarrySpeed[math.min(n, #B.CarrySpeed - 1) + 1]
	services.MovementService.AddSpeed(p, SPEED_ID, if active then mult else 1, if active then math.huge else 0)
	p:SetAttribute("BossCarry", n)
end

-- Quân trang

local function onFloor(): number
	return #(lootFolder :: Folder):GetChildren()
end

-- Mẫu gói quân trang: ServerStorage/BossLootMau (mỗi mẫu là 1 BasePart đã union). Thiếu thì dùng khối vải.
local function packTemplate(): BasePart?
	local folder = ServerStorage:FindFirstChild(LOOT_TEMPLATE_FOLDER)
	if not folder then
		return nil
	end
	local list = {}
	for _, item in folder:GetChildren() do
		if item:IsA("BasePart") then
			table.insert(list, item)
		end
	end
	return if #list > 0 then list[math.random(1, #list)] else nil
end

local function makePack(pos: Vector3, point: string?): BasePart
	local template = packTemplate()
	local pack: BasePart
	if template then
		pack = template:Clone()
	else
		pack = Instance.new("Part")
		pack.Size = Vector3.new(2, 0.8, 1.4)
		pack.Color = LOOT_COLOR
		pack.Material = Enum.Material.Fabric
	end
	pack.Name = "GoiQuanTrang"
	pack.Anchored = true
	pack.CanCollide = false
	pack.CanTouch = false
	pack.CFrame = CFrame.new(pos.X, floorY + pack.Size.Y / 2, pos.Z)
		* CFrame.Angles(0, math.rad(math.random(0, 359)), 0)
	if point then
		pack:SetAttribute("Point", point)
	end
	pack.Parent = lootFolder
	CollectionService:AddTag(pack, LOOT_TAG)
	return pack
end

local function refill()
	local folder = lootFolder :: Folder
	local used: { [string]: boolean } = {}
	for _, pack in folder:GetChildren() do
		local point = pack:GetAttribute("Point")
		if typeof(point) == "string" then
			used[point] = true
		end
	end
	while onFloor() < (need - held()) + B.ExtraOnFloor do
		local dark, any = {}, {}
		for _, point in lootPoints do
			if not used[point.Name] then
				table.insert(any, point)
				if not BossService.IsLit(point.Position) then
					table.insert(dark, point)
				end
			end
		end
		local pool = if #dark > 0 then dark else any
		if #pool == 0 then
			break
		end
		local point = pool[math.random(#pool)]
		used[point.Name] = true
		makePack(point.Position, point.Name)
	end
end

local function clearLoot()
	if lootFolder then
		lootFolder:ClearAllChildren()
	end
end

-- Gục: rơi DropOnDown bộ quanh vị trí `at` (chỗ trống trên sàn), số còn lại về điểm gốc (điểm gốc đang có gói
-- hoặc bộ nhặt từ gói rơi thì refill rải lại ở điểm khác)
local function dropAll(p: Player, at: Vector3)
	local n = carry[p] or 0
	if n <= 0 then
		return
	end
	local from = carriedFrom[p] or {}
	carry[p] = 0
	carriedFrom[p] = {}
	applySpeed(p)
	local dropped = math.min(n, B.DropOnDown)
	local used: { [string]: boolean } = {}
	for _, pack in (lootFolder :: Folder):GetChildren() do
		local point = pack:GetAttribute("Point")
		if typeof(point) == "string" then
			used[point] = true
		end
	end
	local moc = (arena :: Model):FindFirstChild("Moc") :: Instance
	local points = moc:FindFirstChild("DiemQuanTrang") :: Instance
	for i = dropped + 1, n do
		local name = from[i]
		local point = if name and name ~= "" and not used[name] then points:FindFirstChild(name) else nil
		if point and point:IsA("BasePart") then
			used[name] = true
			makePack(point.Position, name)
		end
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { structureOf(arena :: Model) }
	local function free(pos: Vector3): boolean
		for _, part in workspace:GetPartBoundsInBox(CFrame.new(pos.X, floorY + 1.5, pos.Z), Vector3.new(2, 2, 2), params) do
			if part.CanCollide and part.Name ~= "San" then
				return false
			end
		end
		return true
	end
	for _ = 1, dropped do
		local spot = Vector3.new(at.X, floorY, at.Z)
		for _ = 1, 12 do
			local angle = math.random() * math.pi * 2
			local r = B.DropRadius * (0.5 + math.random() * 0.5)
			local candidate = Vector3.new(at.X + math.cos(angle) * r, floorY, at.Z + math.sin(angle) * r)
			if free(candidate) then
				spot = candidate
				break
			end
		end
		local pack = makePack(spot, nil)
		pack:SetAttribute("Dropped", true)
	end
	refill()
	print(`[BossService] {p.Name} gục, rơi {dropped}/{n} bộ quân trang, còn lại về chỗ cũ`)
end

-- Đồ bị ám

local function restoreHaunts()
	for _, h in haunts do
		h.model:PivotTo(h.pivot)
		if h.sound then
			h.sound:Destroy()
		end
	end
	table.clear(haunts)
end

-- Tiếng lạch cạch lúc rung (âm 3D tại cụm đồ, ai ở gần cũng nghe)
local function makeRattle(m: Model): Sound?
	local part = m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
	if part == nil or B.HauntSoundId == "" then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = "BossHauntRattle"
	sound.SoundId = B.HauntSoundId
	sound.Looped = true
	sound.Volume = B.HauntSoundVolume
	sound.RollOffMaxDistance = B.HauntViewRange + 10
	sound.Parent = part
	return sound
end

local function setShaking(h: Haunt, who: Player?, t: number)
	if h.who == who then
		return
	end
	h.who = who
	h.since = t
	if who == nil then
		h.model:PivotTo(h.pivot)
		if h.sound then
			h.sound:Stop()
		end
	elseif h.sound and not h.sound.IsPlaying then
		h.sound:Play()
	end
end

local function pickHaunts()
	restoreHaunts()
	local moc = (arena :: Model):FindFirstChild("Moc") :: Instance
	local spawn = (moc:FindFirstChild("DiemHoiSinh") :: BasePart).Position
	local pool = {}
	for _, m in hauntables do
		if m.Parent and (flat(m:GetPivot().Position) - flat(spawn)).Magnitude > B.HauntSafeFromSpawn then
			table.insert(pool, m)
		end
	end
	for i = #pool, 2, -1 do
		local j = math.random(i)
		pool[i], pool[j] = pool[j], pool[i]
	end
	for i = 1, math.min(B.HauntCount[#B.HauntCount], #pool) do
		local m = pool[i]
		local cf, size = m:GetBoundingBox()
		table.insert(haunts, {
			model = m,
			pivot = m:GetPivot(),
			center = cf.Position,
			radius = size.Magnitude / 2,
			sound = makeRattle(m),
			armed = true,
			who = nil,
			since = 0,
		})
	end
end

-- Người chơi đang nhìn vào cụm đồ: trong tầm, hướng nhìn (FlashlightService.Look, như gương của ScareService) lệch
-- tâm cụm đồ không quá HauntLookAngle + góc nửa cụm đồ, và không bị vật khác che
local function looksAt(p: Player, h: Haunt): boolean
	local character = p.Character
	local head = character and character:FindFirstChild("Head")
	if head == nil or not head:IsA("BasePart") then
		return false
	end
	local eye = head.Position
	local offset = h.center - eye
	local distance = offset.Magnitude
	if distance > B.HauntViewRange or distance < 0.5 then
		return false
	end
	local look = services.FlashlightService.Look(p)
	local spread = math.deg(math.atan(h.radius / distance))
	if look:Dot(offset.Unit) < math.cos(math.rad(math.min(B.HauntLookAngle + spread, 80))) then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character :: Instance, h.model }
	local hit = workspace:Raycast(eye, offset, params)
	return hit == nil or (hit.Position - eye).Magnitude >= distance - h.radius
end

local function trigger(h: Haunt, p: Player)
	h.armed = false
	setShaking(h, nil, 0)
	local root = rootOf(p)
	if root == nil then
		return
	end
	local feet = Vector3.new(h.center.X, floorY, h.center.Z)
	local look = Vector3.new(root.Position.X, floorY, root.Position.Z)
	Net.FireClient("Fx", p, "Scare", "Door", CFrame.lookAt(feet, look))
	print(`[BossService] {h.model.Name} hù {p.Name}`)
	local my = token
	task.delay(B.HauntDownDelay, function()
		if token ~= my or not fighting or not inFight[p] then
			return
		end
		local current = services.PlayerState.Get(p)
		if current == "Alive" or current == "Hiding" then
			services.PlayerState.Request(p, "Downed", "boss_haunt")
		end
	end)
end

-- (Tiến 25/12) Đang bị Shade bắt (MonsterAI neo gốc người đó) thì cụm đồ không hù chen vào: camera bị quay về phía Shade
-- nên cứ có cụm đồ bị ám sau lưng nó là đủ HauntSeconds, hai con hiện cùng lúc
local function canHaunt(p: Player): boolean
	local root = rootOf(p)
	return inFight[p] == true and services.PlayerState.Get(p) == "Alive" and root ~= nil and not root.Anchored
end

local function tickHaunts(t: number)
	local awake = B.HauntCount[phase + 1] -- các cụm sau chưa tới nấc: chưa rung
	for i, h in haunts do
		if not h.armed then
			continue
		end
		if i > awake then
			setShaking(h, nil, t)
			continue
		end
		-- người đang nhìn giữ lượt; không thì người đầu tiên nhìn vào
		local who: Player? = nil
		if h.who and h.who.Parent and canHaunt(h.who) and looksAt(h.who, h) then
			who = h.who
		else
			for _, p in roster do
				if canHaunt(p) and looksAt(p, h) then
					who = p
					break
				end
			end
		end
		setShaking(h, who, t)
		if who == nil then
			continue
		end
		if t - h.since >= B.HauntSeconds then
			trigger(h, who)
		else
			local a = B.HauntShake
			local jitter = CFrame.new((math.random() - 0.5) * a, 0, (math.random() - 0.5) * a)
				* CFrame.Angles(math.rad((math.random() - 0.5) * B.HauntTilt), 0, math.rad((math.random() - 0.5) * B.HauntTilt))
			h.model:PivotTo(h.pivot * jitter)
		end
	end
end

-- Một người rời trận (thoát game, hoặc hết sanity): tính lại số bộ cần, rải bù bộ người đó mang theo. Không còn ai thì thua
local function leaveFight(p: Player, reason: string)
	inFight[p] = nil
	escaped[p] = nil
	carry[p] = nil
	carriedFrom[p] = nil
	local i = table.find(roster, p)
	if i then
		table.remove(roster, i)
	end
	if fighting and i and #roster > 0 then
		need = byCount(B.UniformsNeed)
		refill()
	end
	if fighting and #roster == 0 then
		BossService._Finish(false, reason)
	end
end

local function setup()
	if ready then
		return
	end
	ready = true
	local model = findArena()
	arena = model
	setupGroups()
	setupLamps(model)
	scanDarkPoints(model)
	setupGates(model)
	local moc = model:FindFirstChild("Moc")
	local points = moc and moc:FindFirstChild("DiemQuanTrang")
	assert(points, "[BossService] Thiếu KhuBoss.Moc.DiemQuanTrang")
	for _, point in points:GetChildren() do
		if point:IsA("BasePart") then
			table.insert(lootPoints, point)
		end
	end
	for _, m in structureOf(model):GetDescendants() do
		if m:IsA("Model") and m:GetAttribute("BossHauntable") == true then
			table.insert(hauntables, m)
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "GoiQuanTrang"
	folder.Parent = model
	lootFolder = folder

	local behavior = {
		roam = function(m: Model): Vector3?
			local root = m:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root == nil or #darkPoints == 0 then
				return nil
			end
			local here = root.Position
			for _ = 1, 12 do
				local point = darkPoints[math.random(#darkPoints)]
				if (point - here).Magnitude > 12 and not crossesLight(here, point) then
					return point
				end
			end
			return nearestDark(here)
		end,
		mayChase = function(_m: Model, p: Player): boolean
			local root = rootOf(p)
			return fighting and inFight[p] == true and root ~= nil and not BossService.IsLit(root.Position)
		end,
		rejoinPoints = function(_m: Model): { Vector3 }?
			return darkPoints
		end,
		-- Người trong đèn: điểm tối đầu tiên trên đường từ người đó về Shade (mép vùng sáng), cách thêm 1 stud
		stareSpot = function(m: Model, p: Player): Vector3?
			local root = m:FindFirstChild("HumanoidRootPart")
			local target = rootOf(p)
			if root == nil or not root:IsA("BasePart") or target == nil or not fighting or inFight[p] ~= true
				or not BossService.IsLit(target.Position) then
				return nil
			end
			local here = root.Position
			local from = Vector3.new(target.Position.X, here.Y, target.Position.Z)
			local distance = (here - from).Magnitude
			for d = 1, distance do
				if not BossService.IsLit(from:Lerp(here, d / distance)) then
					return from:Lerp(here, math.min(1, (d + 1) / distance))
				end
			end
			return nil
		end,
		onCatch = function(m: Model, p: Player, _pos: Vector3)
			placeForScare(m, p)
		end,
	}
	for level = 0, #B.ShadeSpeed - 2 do
		local kind = kindFor(level)
		ensureShadeKind(kind)
		services.MonsterAI.SetBehavior(kind, behavior)
	end
	-- Nấc cuối (cổng mở): không sợ sáng, dí người trong trận ở bất cứ đâu (vẫn phải thấy được)
	local top = kindFor(#B.ShadeSpeed - 1)
	ensureShadeKind(top)
	services.MonsterAI.SetBehavior(top, {
		roam = behavior.roam,
		mayChase = function(_m: Model, p: Player): boolean
			return fighting and inFight[p] == true
		end,
		rejoinPoints = behavior.rejoinPoints,
		onCatch = behavior.onCatch,
	})

	services.InteractionService.Register(LOOT_TAG, {
		HoldSeconds = B.PickHoldSeconds,
		MaxDistance = B.PickRange,
		Text = "Take uniform",
		DoneSound = true,
		CanUse = function(p: Player, _target: Instance): boolean
			return fighting and inFight[p] == true and (carry[p] or 0) < B.MaxCarry and held() < need
		end,
		OnComplete = function(p: Player, target: Instance)
			BossService._Pick(p, target)
		end,
	})
	-- Vặn cầu dao: giữ E thì thanh vùng lên (tickZones), giữ tới đầy thì xong. Thả giữa chừng thì thanh giữ nguyên
	services.InteractionService.Register(SWITCH_TAG, {
		HoldSeconds = function(_p: Player, target: Instance): number
			local lamp = lamps[target:GetAttribute("BossSwitch") :: any]
			local left = if lamp then 1 - lamp.charge else 1
			return math.max(0.3, left * byCount(B.SwitchHoldSeconds))
		end,
		Text = "Crank the breaker",
		CanUse = function(p: Player, target: Instance): boolean
			local lamp = lamps[target:GetAttribute("BossSwitch") :: any]
			return fighting and inFight[p] == true and lamp ~= nil and lamp.lockUntil == nil and lamp.charge < 0.99
		end,
		ShouldStop = function(_p: Player, target: Instance): string?
			local lamp = lamps[target:GetAttribute("BossSwitch") :: any]
			if lamp then
				crankAt[lamp.id] = os.clock()
			end
			return nil
		end,
		OnComplete = function(_p: Player, target: Instance)
			local lamp = lamps[target:GetAttribute("BossSwitch") :: any]
			if lamp and fighting and lamp.lockUntil == nil then
				lamp.charge = 1
			end
		end,
	})

	-- Gục: rơi hết quân trang; tự đứng dậy sớm theo quota (KnockdownService mặc định 30 giây)
	services.KnockdownService.Downed:Connect(function(p: Player)
		if not (fighting and inFight[p]) then
			return
		end
		local root = rootOf(p)
		if root then
			dropAll(p, root.Position)
		end
		local my = token
		task.delay(byCount(B.SelfReviveSeconds), function()
			if token == my and fighting and services.PlayerState.Get(p) == "Downed" then
				services.KnockdownService.Revive(p, nil, "auto")
			end
		end)
	end)

	Players.PlayerRemoving:Connect(function(p)
		leaveFight(p, "NoPlayers")
	end)
	-- Hết sanity: rơi quân trang rồi rời trận. Người đã qua cổng (inFight nil) thì không tính
	services.PlayerState.Changed:Connect(function(p: Player, _old: string, new: string)
		if new ~= "Dead" or not (fighting and inFight[p]) then
			return
		end
		local root = rootOf(p)
		if root then
			dropAll(p, root.Position)
		end
		leaveFight(p, "AllDead")
		applySpeed(p)
		print(`[BossService] {p.Name} hết sanity, rời trận (còn {#roster} người)`)
	end)
end

-- Trạng thái cho HUD

local function escapedCount(): number
	local n = 0
	for _, p in roster do
		if escaped[p] then
			n += 1
		end
	end
	return n
end

local function publish()
	state:SetAttribute("Out", escapedCount())
	state:SetAttribute("Players", #roster)
	state:SetAttribute("Need", need)
	state:SetAttribute("Got", held())
	state:SetAttribute("MaxCarry", B.MaxCarry)
	state:SetAttribute("EscapeOpen", escapeOpen)
	state:SetAttribute("Attempt", attempt)
	state:SetAttribute("MaxAttempts", B.MaxAttempts)
	state:SetAttribute("EndsAt", endsAt)
	local lit = 0
	for id, lamp in lamps do
		if id ~= DOOR_LAMP and lamp.on then
			lit += 1
		end
	end
	state:SetAttribute("ZonesLit", lit)
	state:SetAttribute("ZonesNeed", byCount(B.ZonesToWin))
	local warn, cut = {}, {}
	local warnAt, cutUntil = math.huge, math.huge
	for id, lamp in lamps do
		if lamp.warnUntil then
			table.insert(warn, id)
			warnAt = math.min(warnAt, lamp.warnUntil)
		elseif lamp.lockUntil then
			table.insert(cut, id)
			cutUntil = math.min(cutUntil, lamp.lockUntil)
		end
	end
	table.sort(warn)
	table.sort(cut)
	state:SetAttribute("CutWarn", table.concat(warn, ", "))
	state:SetAttribute("CutWarnAt", if #warn > 0 then warnAt else 0)
	state:SetAttribute("CutOff", table.concat(cut, ", "))
	state:SetAttribute("CutOffUntil", if #cut > 0 then cutUntil else 0)
end

-- Lượt

local function doorCFrame(i: number): CFrame
	local moc = (arena :: Model):FindFirstChild("Moc") :: Instance
	local spawn = moc:FindFirstChild("DiemHoiSinh") :: BasePart
	local offsets = { Vector3.new(-2.5, 0, -1), Vector3.new(2.5, 0, -1), Vector3.new(-2.5, 0, 2), Vector3.new(2.5, 0, 2) }
	local pos = spawn.Position + offsets[((i - 1) % #offsets) + 1] + Vector3.new(0, 3, 0)
	return CFrame.lookAt(pos, pos + Vector3.zAxis)
end

local function sendToDoor(p: Player, i: number)
	local character = p.Character
	if character == nil then
		return
	end
	local current = services.PlayerState.Get(p)
	if current == "Hiding" then
		services.HidingService.Eject(p)
	elseif current == "Downed" then
		services.KnockdownService.Revive(p, nil, "boss")
	end
	local cf = doorCFrame(i)
	pcall(function()
		p:RequestStreamAroundAsync(cf.Position)
	end)
	character:PivotTo(cf)
end

local function resetLamps()
	for id, lamp in lamps do
		lamp.on = id == DOOR_LAMP
		lamp.charge = 0
		lamp.warnUntil = nil
		lamp.lockUntil = nil
		lamp.eatSince = nil
		lamp.eatOffAt = nil
		if lamp.switch then
			services.InteractionService.SetEnabled(lamp.switch, true)
		end
		paint(lamp)
	end
end

local function spawnShade(at: CFrame?)
	if shade and shade.Parent then
		shade:Destroy()
	end
	local cf = at
	if cf == nil then
		local moc = (arena :: Model):FindFirstChild("Moc") :: Instance
		local spot = moc:FindFirstChild("DiemShade") :: BasePart
		cf = CFrame.new(spot.Position + Vector3.new(0, 3, 0))
	end
	shadeKind = kindFor(phase)
	shade = services.MonsterAI.SpawnAt(shadeKind, cf :: CFrame)
end

local function schedule()
	table.clear(cuts)
	local t = B.CutFirstWarnSeconds
	while t + B.CutWarnSeconds < B.FightSeconds do
		table.insert(cuts, { warnAt = t, done = false })
		t += B.CutIntervalSeconds
	end
end

local function startCut()
	local count = byCount(B.CutCount)
	local on, off = {}, {}
	for id, lamp in lamps do
		if id ~= DOOR_LAMP and lamp.warnUntil == nil and lamp.lockUntil == nil then
			table.insert(if lamp.on then on else off, lamp)
		end
	end
	local function shuffle(list: { Lamp })
		for i = #list, 2, -1 do
			local j = math.random(i)
			list[i], list[j] = list[j], list[i]
		end
	end
	shuffle(on)
	shuffle(off)
	local ids = {}
	for _, lamp in table.move(off, 1, #off, #on + 1, on) do
		if #ids >= count then
			break
		end
		lamp.warnUntil = now() + B.CutWarnSeconds
		table.insert(ids, lamp.id)
	end
	print(`[BossService] báo cắt đèn {table.concat(ids, ", ")} sau {B.CutWarnSeconds} giây`)
end

-- Cả nhóm đang mang đủ tổng số bộ
local function allCarrying(): boolean
	return #roster > 0 and held() >= need
end

-- Điểm này đã qua hẳn một cổng chưa: trong vùng thoát (BossExit), hoặc ngay sau cửa chắn GateSafeDepth stud trở ra
local function pastGate(pos: Vector3): boolean
	for _, gate in gates do
		local cf, size = gate.exit.CFrame, gate.exit.Size
		local rel = cf:PointToObjectSpace(pos)
		if math.abs(rel.Y) <= size.Y and math.abs(rel.X) <= size.X / 2 then
			if math.abs(rel.Z) <= size.Z / 2 then
				return true
			end
			local block = gate.block
			if block then
				local out = flat(gate.exit.Position) - flat(block.Position)
				local depth = (flat(pos) - flat(block.Position)):Dot(out.Unit)
				if depth >= B.GateSafeDepth and depth <= out.Magnitude + size.Z then
					return true
				end
			end
		end
	end
	return false
end

-- Cổng đang mở: ai vừa bước qua thì thoát luôn
local function tickEscapes()
	for _, p in roster do
		local root = rootOf(p)
		local current = services.PlayerState.Get(p)
		if not escaped[p] and root and not root.Anchored and (current == "Alive" or current == "Downed") and pastGate(root.Position) then
			escaped[p] = true
			inFight[p] = nil -- Shade, đồ bị ám, đèn pin thôi tính người này
			applySpeed(p)
			if current == "Downed" then
				services.KnockdownService.Revive(p, nil, "boss")
			end
			setGroup(p.Character :: Instance, BLOCKED_GROUP) -- không quay lại sảnh được
			p:SetAttribute("BossOut", true)
			print(`[BossService] {p.Name} đã thoát ({escapedCount()}/{#roster})`)
		end
	end
end

-- Shade mạnh dần ------------------------------------------------------------------------------------------

local function shadeRoot(): BasePart?
	local model = shade
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Có đường nhìn thẳng giữa hai điểm (không tính nhân vật, Shade)
local function clearLine(a: Vector3, b: Vector3, ignore: { Instance }): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	return workspace:Raycast(a, b - a, params) == nil
end

local function zonesLit(): number
	local n = 0
	for id, lamp in lamps do
		if id ~= DOOR_LAMP and lamp.on then
			n += 1
		end
	end
	return n
end

-- Nhóm đã tới gần lúc mở cổng chừng nào (0–1): nửa là quân trang đang mang, nửa là vùng đang sáng
local function progress(): number
	return (math.min(held() / need, 1) + math.min(zonesLit() / byCount(B.ZonesToWin), 1)) / 2
end

-- Nấc theo tiến độ (lên lẫn xuống): đổi sang loại quái nấc mới ngay tại chỗ
local function updatePhase()
	if escapeOpen or need <= 0 then
		return
	end
	local top = #B.ShadeSpeed - 1 -- nấc cuối dành cho lúc cổng mở
	local level = math.min(math.floor(progress() * top + 1e-6), top - 1)
	if level == phase then
		return
	end
	local old = shade
	if old and old:GetAttribute("AIState") == "Catch" then
		return -- đang hù người ta: đổi nấc sau khi hù xong
	end
	local up = level > phase
	phase = level
	local target = if old and old.Parent then services.MonsterAI.TargetOf(old) else nil
	spawnShade(if old and old.Parent then old:GetPivot() else nil) -- model mẫu giống nhau: giữ đúng pivot cũ
	if target and shade then
		services.MonsterAI.Hunt(shade, target, false) -- đang dí ai thì con mới dí tiếp người đó
	end
	state:SetAttribute("ShadePhase", phase)
	if up then
		state:SetAttribute("ShadePhaseAt", now()) -- HUD báo "Shade nhanh hơn" chỉ khi lên nấc
	end
	print(`[BossService] Shade {if up then "lên" else "xuống"} nấc {phase} ({shadeKind})`)
end

-- Thanh tiến độ các vùng: đang vặn thì lên, còn lại giữ nguyên. Đèn sáng khi thanh >= ZoneLitAt và không bị cắt
local function tickZones(dt: number)
	local clock = os.clock()
	local fill = byCount(B.SwitchHoldSeconds)
	for id, lamp in lamps do
		if id == DOOR_LAMP then
			continue
		end
		if lamp.lockUntil == nil and clock - (crankAt[id] or -math.huge) < 0.3 then
			lamp.charge = math.min(1, lamp.charge + dt / fill)
			lamp.eatOffAt = nil -- đang bị ăn mà vặn thì cứu được đèn
			lamp.eatSince = nil
		end
		local want = lamp.lockUntil == nil and lamp.charge >= B.ZoneLitAt
		if lamp.eatOffAt == nil and want ~= lamp.on then
			lamp.on = want
			paint(lamp)
		end
		local shown = math.floor(lamp.charge * 100) / 100 -- so với số đang hiện: bị ăn hay sang lượt mới thì cũng cập nhật
		if lamp.switch and lamp.switch:GetAttribute("BossCharge") ~= shown then
			lamp.switch:SetAttribute("BossCharge", shown)
		end
	end
end

-- Shade đứng ở mép vùng sáng đủ lâu thì đèn chập rồi tắt
local function tickEatLamps(t: number)
	local root = shadeRoot()
	for id, lamp in lamps do
		if lamp.eatOffAt then
			if t >= lamp.eatOffAt then
				lamp.eatOffAt = nil
				lamp.on = false
				lamp.charge = 0 -- bị ăn: vùng phải vặn lại từ đầu
				paint(lamp)
				print(`[BossService] Shade ăn đèn {id}`)
			else
				paint(lamp, math.floor(t * 8) % 2 == 1)
			end
			continue
		end
		local near = false
		if root and not escapeOpen and id ~= DOOR_LAMP and lamp.on and lamp.warnUntil == nil and lamp.lockUntil == nil then
			local d = (flat(lamp.part.Position) - flat(root.Position)).Magnitude
			near = d >= B.LightRadius - 1 and d <= B.LightRadius + B.ShadeEatEdge
		end
		if not near then
			lamp.eatSince = nil
		elseif lamp.eatSince == nil then
			lamp.eatSince = t
		elseif t - (lamp.eatSince :: number) >= B.ShadeEatSeconds[phase + 1] then
			lamp.eatSince = nil
			lamp.eatOffAt = t + B.ShadeEatFlickerSeconds
		end
	end
end

-- Đèn pin: mồi, chập khi Shade gần, rọi thẳng thì Shade khựng
local function tickFlashlights(t: number, dt: number)
	local model = shade
	local root = shadeRoot()
	if model == nil or root == nil then
		return
	end
	local flashlight = services.FlashlightService
	local clock = os.clock()
	local eye = root.Position + Vector3.new(0, 2, 0)
	for _, p in roster do
		local r = rootOf(p)
		local character = p.Character
		local head = character and character:FindFirstChild("Head")
		if inFight[p] ~= true or r == nil or character == nil or head == nil or not head:IsA("BasePart")
			or services.PlayerState.Get(p) ~= "Alive" then
			beamTime[p] = 0
			continue
		end
		local on = flashlight.IsOn(p)
		local distance = (r.Position - root.Position).Magnitude
		local ignore = { character :: Instance, model :: Instance }
		-- Shade gần: đèn pin chập chờn
		if on and distance <= B.FlashlightFlickRange and clock >= (flickReadyAt[p] or 0) then
			flickReadyAt[p] = clock + B.FlashlightFlickEvery
			flashlight.Flick(p)
		end
		-- Rọi thẳng vào Shade
		local offset = eye - head.Position
		local aimed = on and distance <= B.BeamRange and flashlight.Look(p):Dot(offset.Unit) >= math.cos(math.rad(B.BeamAngle))
			and clearLine(head.Position, eye, ignore)
		if aimed and clock >= (beamReadyAt[p] or 0) then
			beamTime[p] = (beamTime[p] or 0) + dt
			if beamTime[p] >= B.BeamSeconds then
				beamTime[p] = 0
				beamReadyAt[p] = clock + B.BeamCooldown
				stunUntil = clock + B.BeamStunSeconds
				-- Rọi đèn không tự làm mình chết: chừa lại 1
				services.SanityService.Change(p, -math.min(B.BeamSanityLoss, services.SanityService.Get(p) - 1), "boss_beam")
				services.MonsterAI.Stun(model, B.BeamStunSeconds)
				local my = token
				task.delay(B.BeamStunSeconds, function()
					if token == my and fighting and shade == model and model.Parent then
						services.MonsterAI.Hunt(model, p, true) -- nhớ mặt: lao vào người vừa rọi
					end
				end)
				print(`[BossService] {p.Name} rọi đèn pin vào Shade: khựng {B.BeamStunSeconds}s`)
			end
		else
			beamTime[p] = 0
		end
		-- Đèn pin là mồi: bật đèn trong tối thì Shade thấy từ xa và dí
		if not escapeOpen and on and not BossService.IsLit(r.Position) and distance <= B.FlashlightBaitRange
			and clock >= (baitReadyAt[p] or 0) and clock >= stunUntil and model:GetAttribute("AIState") ~= "Chase"
			and clearLine(eye, head.Position, ignore) then
			baitReadyAt[p] = clock + B.FlashlightBaitCooldown
			services.MonsterAI.Hunt(model, p, false)
		end
	end
	-- Đợt cắt đèn: đèn pin cả nhóm chập vài giây
	if cutFlickAt > 0 and t >= cutFlickAt then
		cutFlickAt = 0
		for _, p in roster do
			for i = 0, B.CutFlashlightFlicks - 1 do
				task.delay(i * Config.Flashlight.FlickSeconds, function()
					if fighting and inFight[p] then
						flashlight.Flick(p)
					end
				end)
			end
		end
	end
end

local function tick()
	local t = now()
	for _, c in cuts do
		if not c.done and t - fightStart >= c.warnAt then
			c.done = true
			startCut()
		end
	end
	local blink = math.floor(t * B.WarnBlinkPerSecond) % 2 == 1
	for _, lamp in lamps do
		if lamp.warnUntil and t >= lamp.warnUntil then
			lamp.warnUntil = nil
			lamp.on = false -- thanh giữ nguyên: có điện lại thì tự sáng (tickZones)
			lamp.lockUntil = t + B.CutOffSeconds
			lamp.eatSince = nil
			lamp.eatOffAt = nil
			if lamp.switch then
				services.InteractionService.SetEnabled(lamp.switch, false)
			end
			paint(lamp)
			cutFlickAt = t -- đèn pin cả nhóm chập (tickFlashlights)
		elseif lamp.lockUntil and t >= lamp.lockUntil then
			lamp.lockUntil = nil
			if lamp.switch then
				services.InteractionService.SetEnabled(lamp.switch, true)
			end
			paint(lamp)
		elseif lamp.warnUntil then
			paint(lamp, blink)
		end
	end

	-- Shade đứng trúng chỗ vừa sáng: nhảy ra điểm tối gần nhất
	local model = shade
	local root = shadeRoot()
	if model and root and not escapeOpen and BossService.IsLit(root.Position) then
		local dark = nearestDark(root.Position)
		if dark then
			local shift = Vector3.new(dark.X - root.Position.X, 0, dark.Z - root.Position.Z)
			model:PivotTo(model:GetPivot() + shift)
		end
	end

	tickZones(B.TickSeconds)
	tickHaunts(os.clock())
	tickEatLamps(t)
	tickFlashlights(t, B.TickSeconds)
	updatePhase()

	-- Cả nhóm đủ bộ và đủ vùng sáng: mở cổng (mở rồi thì để mở tới hết lượt)
	if not escapeOpen and allCarrying() and zonesLit() >= byCount(B.ZonesToWin) then
		escapeOpen = true
		setGatesOpen(true)
		state:SetAttribute("ShadePhaseAt", now())
		print("[BossService] cả nhóm đủ quân trang, đủ vùng sáng: mở cổng Bắc, Nam")
		-- Nấc cuối: Shade không sợ sáng, vẫn dí như quái thường (tìm đường, tường che tầm nhìn)
		phase = #B.ShadeSpeed - 1
		spawnShade(if shade and shade.Parent then shade:GetPivot() else nil)
	end
	if escapeOpen then
		tickEscapes()
	end
	publish()
end

local runAttempt: (number) -> ()

local function loop(my: number)
	while token == my and fighting do
		tick()
		local out = escapedCount()
		if #roster > 0 and out == #roster then
			BossService._Finish(true, "Done")
			return
		end
		if now() >= endsAt then
			if out > 0 then
				BossService._Finish(true, "Done") -- có người đã ra: không đánh lại, người còn kẹt thì không sống sót
			elseif attempt < B.MaxAttempts then
				state:SetAttribute("Phase", "Retry")
				state:SetAttribute("RetryAt", now() + B.RetryDelaySeconds)
				print(`[BossService] thua lượt {attempt}, đánh lại sau {B.RetryDelaySeconds} giây`)
				if shade and shade.Parent then
					shade:Destroy()
				end
				shade = nil
				for _, p in roster do
					services.KnockdownService.Revive(p, nil, "boss") -- chờ đánh lại thì thôi mất sanity
				end
				task.wait(B.RetryDelaySeconds)
				if token == my and fighting then
					runAttempt(attempt + 1)
				end
			else
				BossService._Finish(false, "Timeout")
			end
			return
		end
		task.wait(B.TickSeconds)
	end
end

runAttempt = function(n: number)
	token += 1
	local my = token
	attempt = n
	escapeOpen = false
	phase = 0
	stunUntil = 0
	cutFlickAt = 0
	table.clear(crankAt)
	table.clear(beamTime)
	table.clear(beamReadyAt)
	table.clear(baitReadyAt)
	table.clear(flickReadyAt)
	state:SetAttribute("ShadePhase", 0)
	state:SetAttribute("ShadePhaseAt", 0)
	setGatesOpen(false)
	table.clear(escaped)
	for _, p in roster do
		carry[p] = 0
		carriedFrom[p] = {}
		applySpeed(p)
		p:SetAttribute("BossOut", false)
	end
	resetLamps()
	clearLoot()
	refill()
	pickHaunts()
	schedule()
	for i, p in roster do
		if n > 1 then
			local before = sanityAtStart[p]
			if before then
				services.SanityService.Change(p, before - services.SanityService.Get(p), "boss_retry")
			end
		end
		task.spawn(sendToDoor, p, i)
	end
	spawnShade()
	-- Lượt đầu chừa GuideSeconds đọc bảng cách chơi (BossHUD): đồng hồ, lịch cắt đèn tính từ sau đó
	fightStart = now() + (if n == 1 then B.GuideSeconds else 0)
	state:SetAttribute("GuideUntil", if n == 1 then fightStart else 0)
	endsAt = fightStart + B.FightSeconds
	state:SetAttribute("Phase", "Fight")
	state:SetAttribute("RetryAt", 0)
	print(`[BossService] lượt {n}/{B.MaxAttempts}: {#roster} người, cần {need} bộ, Shade {shadeKind}, {#haunts} đồ bị ám`)
	publish()
	task.spawn(loop, my)
end

-- API

-- Trường gọi sau khi tập hợp. Main (bootstrap) cũng gọi Start() không đối số lúc khởi động: bỏ qua.
function BossService.Start(players: { Player }?)
	if players == nil then
		return
	end
	if fighting then
		warn("[BossService] Start khi trận đang chạy: bỏ qua")
		return
	end
	setup()
	table.clear(roster)
	table.clear(inFight)
	table.clear(carry)
	table.clear(carriedFrom)
	table.clear(sanityAtStart)
	for _, p in players do
		if p.Parent == Players and #roster < 4 then
			table.insert(roster, p)
			inFight[p] = true
			p:SetAttribute("BossIn", true)
			local short = B.StartSanity - services.SanityService.Get(p)
			if short > 0 then
				services.SanityService.Change(p, short, "boss_start")
			end
			sanityAtStart[p] = services.SanityService.Get(p)
		end
	end
	if #roster == 0 then
		warn("[BossService] Start không có người chơi")
		return
	end
	need = byCount(B.UniformsNeed)
	fighting = true
	state:SetAttribute("Result", "")
	runAttempt(1)
end

function BossService.IsRunning(): boolean
	return fighting
end

-- Người đã thoát qua cổng trong lượt vừa rồi (NightDirector: người sống sót khi thắng)
function BossService.Escaped(): { Player }
	local list = {}
	for _, p in roster do
		if escaped[p] and p.Parent ~= nil then
			table.insert(list, p)
		end
	end
	return list
end

-- Dừng ngang (vd Trường huỷ đêm). Phát Ended(false, "Stopped").
function BossService.Stop()
	if fighting then
		BossService._Finish(false, "Stopped")
	end
end

-- Nội bộ (InteractionService gọi qua spec)

function BossService._Pick(p: Player, target: Instance)
	if not fighting or not inFight[p] or target.Parent ~= lootFolder then
		return
	end
	local n = carry[p] or 0
	if n >= B.MaxCarry or held() >= need then
		return
	end
	carry[p] = n + 1
	local point = target:GetAttribute("Point")
	carriedFrom[p] = carriedFrom[p] or {}
	table.insert(carriedFrom[p], if typeof(point) == "string" then point else "")
	applySpeed(p)
	if target:IsA("BasePart") then
		services.NoiseService.Emit(target.Position, B.PickNoise, "task", p) -- Shade nghe được, tới xem
	end
	target:Destroy()
	print(`[BossService] {p.Name} mang {carry[p]}/{B.MaxCarry} bộ (cả nhóm {held()}/{need})`)
	refill()
	publish()
end

function BossService._Finish(won: boolean, reason: string)
	if not fighting then
		return
	end
	fighting = false
	token += 1
	if shade and shade.Parent then
		shade:Destroy()
	end
	shade = nil
	clearLoot()
	restoreHaunts()
	setGatesOpen(false)
	for _, lamp in lamps do
		lamp.warnUntil = nil
		lamp.lockUntil = nil
		lamp.eatSince = nil
		lamp.eatOffAt = nil
		lamp.on = true -- trận xong: bật hết đèn
		lamp.charge = 1
		if lamp.switch then
			services.InteractionService.SetEnabled(lamp.switch, false)
		end
		paint(lamp)
	end
	for _, p in roster do
		carry[p] = 0
		applySpeed(p)
		p:SetAttribute("BossOut", false)
		if escaped[p] and p.Character then
			setGroup(p.Character, "Default")
		end
	end
	for _, p in Players:GetPlayers() do
		p:SetAttribute("BossIn", false) -- gồm cả người chết giữa trận, không còn trong roster
	end
	table.clear(inFight)
	escapeOpen = false
	state:SetAttribute("Phase", "Ended")
	state:SetAttribute("Result", if won then "Won" else "Lost")
	state:SetAttribute("ResultReason", reason)
	publish()
	print(`[BossService] kết thúc: {if won then "thắng" else "thua"} ({reason}), lượt {attempt}`)
	BossService.Ended:Fire(won, reason)
end

function BossService.Init(s: { [string]: any })
	services = s
	local folder = Instance.new("Folder")
	folder.Name = "BossState"
	folder:SetAttribute("Phase", "Idle")
	folder:SetAttribute("Result", "")
	folder.Parent = ReplicatedStorage
	state = folder
	if s.DebugService then -- DebugService tự chặn: Studio hoặc Config.Dev.Admins (Team Test)
		s.DebugService.Register("boss", function(p: Player, action: string?)
			if action == "start" then
				BossService.Start(Players:GetPlayers())
			elseif action == "win" then
				BossService._Finish(true, "Done")
			elseif action == "lose" then
				endsAt = now() -- hết giờ ngay: thua lượt (còn lượt thì đánh lại)
			elseif action == "stop" then
				BossService.Stop()
			elseif action == "fill" and fighting and inFight[p] then
				carry[p] = math.clamp(need - held() + (carry[p] or 0), 0, B.MaxCarry)
				applySpeed(p)
				refill()
			elseif action == "lights" and fighting then
				for id, lamp in lamps do
					if id ~= DOOR_LAMP and lamp.lockUntil == nil then
						lamp.charge = 1
					end
				end
			else
				print("[BossService] /debug boss start | win | lose | stop | fill | lights")
			end
		end)
	end
end

return BossService