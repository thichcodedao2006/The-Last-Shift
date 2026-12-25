--!strict
-- Services/World/BasketballService (Sinh 25/12) · quả bóng rổ ở sân KTX (khu 2) và sân tập trung (khu 3). Config.Basketball.
--   Bóng là BasePart tên "QuaBongRo" có sẵn trong map; server gắn tag BongRo để bấm E nhặt được.
--   Tự nảy: đêm có trong Config.Basketball.Nights, người chơi đi ngang trong tầm HauntRange thì bóng đang nằm im bật lên,
--   nảy qua nảy lại vài lượt như có người chuyền cho nhau rồi lăn chậm dần. Mỗi lần mọi người rời khỏi sân thì bóng
--   về chỗ cũ và chờ lượt sau.
--   Cầm và ném: bấm E thì bóng gắn vào tay phải (Attribute CarryBall trên Player). Remote BallAction: true là ném theo
--   hướng nhìn, false là thả. Trốn, gục, chết, mất nhân vật thì tự rơi bóng.
--   Ném lần thứ LureThrows (đêm bóng tự nảy, mỗi người mỗi đêm một lần): bóng chạm đất rồi bị kéo ra xa người ném, lại
--   gần thì nó chạy tiếp. Đuổi theo đủ LureChase stud, dồn được bóng vào góc, hoặc quay lưng lại thì ma lao vào mặt
--   (ScareService.Lunge, chỉ người ném thấy ma), rồi bóng về chỗ cũ.
--   Vật lý do server giữ. Mỗi lần nảy gửi Fx "BallBounce" cho người ở gần, client Player/Basketball phát tiếng.
-- Lệnh debug: /debug ball → bóng gần nhất tự nảy ngay | /debug ball home → mọi bóng về chỗ cũ | /debug ball info
--   /debug ball lure → lần ném tới của mình là lần bóng bị kéo đi
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local BasketballService = {}

local TAG = "BongRo"
local BALL_NAME = "QuaBongRo"
local CARRY = "CarryBall"
local TICK_SECONDS = 0.25
local DIRECTIONS = 12 -- số hướng thử khi tìm đường nảy trống

type Lure = {
	p: Player,
	landBy: number, -- os.clock(): quá mốc này thì coi như đã chạm đất
	dragAt: number?, -- os.clock() lúc bắt đầu bị kéo; nil: còn đang bay
	direction: Vector3,
	steerAt: number,
	chaseFrom: Vector3?, -- chỗ người chơi đứng lúc bắt đầu ở gần bóng
}

type Ball = {
	part: BasePart,
	home: CFrame,
	armed: boolean, -- đang chờ người đi ngang
	readyAt: number, -- os.clock() sớm nhất được tự nảy lại
	tossesLeft: number, -- số lượt chuyền còn lại của lần tự nảy này
	tossAt: number, -- từ mốc này, lần chạm đất kế tiếp là một lượt chuyền
	from: Vector3, -- hai đầu của đường chuyền
	to: Vector3,
	velocity: Vector3, -- vận tốc khung trước, để nhận ra cú nảy
	last: Vector3, -- vị trí khung trước, để nhận ra bóng xuyên qua sàn hay tường
	bounceAt: number,
	holder: Player?,
	hand: BasePart?,
	weld: WeldConstraint?,
	lure: Lure?, -- đang nhử người vừa ném
}

local services: { [string]: any } = {}
local balls: { Ball } = {}
local throws: { [number]: number } = {} -- UserId → số lần đã ném trong đêm
local lured: { [number]: boolean } = {} -- UserId đã bị hù ở sân bóng đêm nay

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Người chơi còn sống gần `position` nhất
local function nearest(position: Vector3): (Player?, number)
	local best: Player? = nil
	local bestDistance = math.huge
	for _, p in Players:GetPlayers() do
		local root = rootOf(p)
		if root and services.PlayerState.Get(p) ~= "Dead" then
			local distance = (root.Position - position).Magnitude
			if distance < bestDistance then
				best, bestDistance = p, distance
			end
		end
	end
	return best, bestDistance
end

local function ballOf(p: Player): Ball?
	for _, ball in balls do
		if ball.holder == p then
			return ball
		end
	end
	return nil
end

-- Thả cho vật lý chạy với vận tốc cho trước
local function setLoose(ball: Ball, velocity: Vector3)
	local part = ball.part
	part.Anchored = false
	part:SetNetworkOwner(nil) -- server tính, mọi người thấy như nhau
	part.AssemblyLinearVelocity = velocity
	ball.velocity = velocity
	ball.last = part.Position
end

local function goHome(ball: Ball)
	local part = ball.part
	part.AssemblyLinearVelocity = Vector3.zero
	part.AssemblyAngularVelocity = Vector3.zero
	part.CFrame = ball.home
	part.Anchored = true
	ball.velocity = Vector3.zero
	ball.tossesLeft = 0
	ball.armed = true
end

-- Tự nảy ------------------------------------------------------------------------

-- Vận tốc để rơi xuống cách `offset` theo phương ngang, lên cao `height`
local function arc(offset: Vector3, height: number): Vector3
	local up = math.sqrt(2 * workspace.Gravity * height)
	local seconds = 2 * up / workspace.Gravity
	return Vector3.new(offset.X / seconds, up, offset.Z / seconds)
end

-- Đầu kia của đường chuyền: hướng trống, gần vuông góc với hướng người chơi nhìn tới bóng để bóng chạy ngang trước mặt
local function pickEnd(ball: Ball, viewer: Vector3): Vector3
	local cfg = Config.Basketball
	local start = ball.part.Position
	local toViewer = (viewer - start) * Vector3.new(1, 0, 1)
	toViewer = if toViewer.Magnitude > 0.1 then toViewer.Unit else Vector3.xAxis
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { ball.part }
	local best = start + toViewer:Cross(Vector3.yAxis) * cfg.TossDistance
	local bestScore = -math.huge
	for i = 0, DIRECTIONS - 1 do
		local angle = i / DIRECTIONS * 2 * math.pi
		local direction = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local hit = workspace:Raycast(start + Vector3.new(0, 1, 0), direction * cfg.TossDistance * 1.5, params)
		local free = if hit then hit.Distance / (cfg.TossDistance * 1.5) else 1
		local score = free * 2 - math.abs(direction:Dot(toViewer)) + math.random() * 0.2
		if score > bestScore then
			best, bestScore = start + direction * cfg.TossDistance, score
		end
	end
	return best
end

local function toss(ball: Ball)
	local cfg = Config.Basketball
	ball.tossesLeft -= 1
	local target = ball.to
	ball.from, ball.to = ball.to, ball.from
	ball.tossAt = os.clock() + cfg.TossSeconds
	local offset = (target - ball.part.Position) * Vector3.new(1, 0, 1)
	local velocity = arc(offset * cfg.FirstHop, cfg.TossHeight)
	setLoose(ball, velocity)
	-- xoay theo chiều bay
	local side = Vector3.yAxis:Cross(offset)
	if side.Magnitude > 0.1 then
		ball.part.AssemblyAngularVelocity = side.Unit * cfg.Spin
	end
end

local function haunt(ball: Ball, viewer: Vector3)
	local cfg = Config.Basketball
	ball.armed = false
	ball.readyAt = os.clock() + cfg.CooldownSeconds
	ball.from = ball.part.Position
	ball.to = pickEnd(ball, viewer)
	ball.tossesLeft = cfg.Tosses
	toss(ball)
end

local function hauntAllowed(): boolean
	return Config.Basketball.Nights[services.NightDirector.Night()] == true and services.NightDirector.Phase() == "Night"
end

-- Nhử: bóng bị kéo đi ở lần ném thứ LureThrows ------------------------------------------

local function endLure(ball: Ball)
	local lure = ball.lure
	if lure then
		ball.lure = nil
		services.ScareService.Release(lure.p)
		services.InteractionService.SetEnabled(ball.part, true)
	end
end

local function countThrow(p: Player, ball: Ball)
	local cfg = Config.Basketball
	if not hauntAllowed() or lured[p.UserId] then
		return
	end
	local count = (throws[p.UserId] or 0) + 1
	throws[p.UserId] = count
	-- đang bị dí hoặc đang có cảnh hù khác thì để dành cho lần ném sau
	if count < cfg.LureThrows or not services.ScareService.Hold(p, cfg.LureMaxSeconds) then
		return
	end
	ball.lure = {
		p = p,
		landBy = os.clock() + cfg.LureLandSeconds,
		dragAt = nil,
		direction = Vector3.zero,
		steerAt = 0,
		chaseFrom = nil,
	}
	services.InteractionService.SetEnabled(ball.part, false)
end

-- Hướng chạy: ra xa người chơi, ưu tiên phía còn trống
local function steer(ball: Ball, away: Vector3): Vector3
	local range = Config.Basketball.LureLookAhead
	local ignore: { Instance } = { ball.part }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	local best, bestScore = away, -math.huge
	for i = 0, DIRECTIONS - 1 do
		local direction = CFrame.Angles(0, i / DIRECTIONS * 2 * math.pi, 0):VectorToWorldSpace(away)
		local hit = workspace:Raycast(ball.part.Position, direction * range, params)
		local score = direction:Dot(away) + (if hit then hit.Distance / range else 1) * 1.5
		if score > bestScore then
			best, bestScore = direction, score
		end
	end
	return best
end

local function flat(v: Vector3): Vector3
	return v * Vector3.new(1, 0, 1)
end

local function scare(ball: Ball, p: Player, root: BasePart, look: Vector3)
	local cfg = Config.Basketball
	lured[p.UserId] = true
	endLure(ball)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { p.Character :: Instance, ball.part }
	local hit = workspace:Raycast(root.Position, look * cfg.LureGhostDistance, params)
	local distance = if hit then math.max(hit.Distance - 1, 1) else cfg.LureGhostDistance
	local feet = root.Position + look * distance - Vector3.new(0, 3, 0)
	services.ScareService.Lunge(p, CFrame.lookAt(feet, feet - look))
	ball.readyAt = os.clock() + cfg.CooldownSeconds
	goHome(ball)
end

-- true: bóng đang bị kéo, khung này không tính lăn thường nữa
local function stepLure(ball: Ball, lure: Lure, bounced: boolean, dt: number): boolean
	local cfg = Config.Basketball
	local now = os.clock()
	local p = lure.p
	local root = rootOf(p)
	local chased = p:GetAttribute("ChasedBy")
	if root == nil or services.PlayerState.Get(p) ~= "Alive" or (chased ~= nil and chased ~= "") or not hauntAllowed() then
		endLure(ball)
		return false
	end
	local part = ball.part
	-- Kéo vận tốc ngang về `target`, giữ nguyên độ nảy
	local function pull(target: Vector3)
		local current = part.AssemblyLinearVelocity
		local velocity = flat(current):Lerp(target, 1 - math.exp(-cfg.LureGrip * dt)) + Vector3.new(0, current.Y, 0)
		part.AssemblyLinearVelocity = velocity
		part.AssemblyAngularVelocity = Vector3.yAxis:Cross(flat(velocity)) / (part.Size.X / 2)
		ball.velocity = velocity
	end

	local dragAt = lure.dragAt
	if dragAt == nil then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { part, p.Character :: Instance }
		local onGround = bounced and workspace:Raycast(part.Position, Vector3.new(0, -part.Size.Y, 0), params) ~= nil
		if onGround or now >= lure.landBy then
			lure.dragAt = now + cfg.LureDelaySeconds
		end
		return false
	end

	if now < dragAt then
		pull(Vector3.zero) -- khựng lại bất thường rồi mới bị kéo đi
		return true
	end

	local offset = flat(part.Position - root.Position)
	local distance = offset.Magnitude
	if distance > cfg.ResetRange or now - dragAt > cfg.LureMaxSeconds then
		endLure(ball)
		return false
	end
	local away = if distance > 0.1 then offset.Unit else flat(root.CFrame.LookVector).Unit

	if now - dragAt >= cfg.LurePullSeconds then
		local look = flat(services.FlashlightService.Look(p))
		look = if look.Magnitude > 0.01 then look.Unit else flat(root.CFrame.LookVector).Unit
		if lure.chaseFrom == nil and distance <= cfg.LureKeepRange then
			lure.chaseFrom = root.Position
		end
		local from = lure.chaseFrom
		local chasedFar = from ~= nil and distance <= cfg.LureKeepRange and flat(root.Position - from).Magnitude >= cfg.LureChase
		local turned = look:Dot(away) < math.cos(math.rad(cfg.LureTurnDegrees))
		if chasedFar or turned or distance <= cfg.LureCatchRange then
			scare(ball, p, root, look)
			return true
		end
	end

	-- Lúc đầu tự trôi ra cho người chơi thấy; sau đó chỉ chạy khi bị lại gần, càng gần càng nhanh
	local speed = math.clamp((cfg.LureKeepRange - distance) * cfg.LureSpeedPerStud, 0, cfg.LureMaxSpeed)
	if now - dragAt < cfg.LurePullSeconds then
		speed = math.max(speed, cfg.LurePullSpeed)
	end
	if now >= lure.steerAt then
		lure.steerAt = now + TICK_SECONDS
		lure.direction = steer(ball, away)
	end
	pull(lure.direction * speed)
	return true
end

-- Cầm, ném, thả -------------------------------------------------------------------

-- Gỡ bóng khỏi tay; bóng rơi từ `position` với `velocity`
local function release(ball: Ball, position: Vector3, velocity: Vector3)
	local p = ball.holder
	if ball.weld then
		ball.weld:Destroy()
	end
	ball.holder, ball.hand, ball.weld = nil, nil, nil
	if p then
		p:SetAttribute(CARRY, nil)
	end
	local part = ball.part
	part.Massless = false
	part.CanCollide = true
	part.CFrame = CFrame.new(position)
	setLoose(ball, velocity)
	services.InteractionService.SetEnabled(part, true)
end

local function pickUp(p: Player, ball: Ball)
	local character = p.Character
	local hand = character and character:FindFirstChild("RightHand")
	local grip = hand and hand:FindFirstChild("RightGripAttachment")
	if ball.holder or ballOf(p) or hand == nil or not hand:IsA("BasePart") or grip == nil or not grip:IsA("Attachment") then
		return
	end
	local part = ball.part
	ball.armed = false
	ball.tossesLeft = 0
	ball.readyAt = os.clock() + Config.Basketball.CooldownSeconds
	ball.holder = p
	ball.hand = hand
	services.InteractionService.SetEnabled(part, false)
	part.CanCollide = false
	part.Massless = true
	part.CFrame = grip.WorldCFrame * Config.Basketball.HoldOffset
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = hand
	weld.Part1 = part
	weld.Parent = part
	ball.weld = weld
	part.Anchored = false
	p:SetAttribute(CARRY, true)
	Net.FireClient("Fx", p, "ItemNotice", "Left click to throw, G to drop")
end

local function letGo(p: Player, throw: boolean)
	local ball = ballOf(p)
	if ball == nil then
		return
	end
	local cfg = Config.Basketball
	local character = p.Character
	local head = character and character:FindFirstChild("Head")
	if character == nil or head == nil or not head:IsA("BasePart") then
		release(ball, ball.part.Position, Vector3.zero)
		return
	end
	local look: Vector3 = services.FlashlightService.Look(p)
	look = if look.Magnitude > 0 then look.Unit else head.CFrame.LookVector
	if not throw then
		look = (look * Vector3.new(1, 0, 1))
		look = if look.Magnitude > 0.01 then look.Unit else head.CFrame.LookVector
	end
	-- Rời tay ở trước mặt; sát tường thì lùi lại để bóng không lọt qua tường
	local origin = if throw then head.Position else head.Position - Vector3.new(0, 1.5, 0)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character, ball.part }
	local radius = ball.part.Size.X / 2
	local hit = workspace:Spherecast(origin, radius, look * cfg.ReleaseDistance, params)
	local position = origin + look * (if hit then hit.Distance else cfg.ReleaseDistance)
	if throw then
		release(ball, position, look * cfg.ThrowSpeed + Vector3.new(0, cfg.ThrowLift, 0))
		ball.part.AssemblyAngularVelocity = look:Cross(Vector3.yAxis) * cfg.Spin -- xoáy ngược như ném rổ
		countThrow(p, ball)
	else
		release(ball, position, Vector3.zero)
	end
end

-- Mỗi khung: nhận ra cú nảy, hãm lăn, chuyền lượt kế --------------------------------

local function onBounce(ball: Ball, impact: number)
	local cfg = Config.Basketball
	ball.bounceAt = os.clock()
	local strength = math.clamp(impact / cfg.LoudImpact, 0.1, 1)
	for _, p in Players:GetPlayers() do
		local root = rootOf(p)
		if root and (root.Position - ball.part.Position).Magnitude <= cfg.HearRange then
			Net.FireClient("Fx", p, "BallBounce", ball.part, strength)
		end
	end
end

-- Bóng bay nhanh hoặc bị kẹp có thể lọt qua sàn, tường: đặt lại ở mặt vừa xuyên qua và cho nảy ra
local function stopTunneling(ball: Ball)
	local part = ball.part
	local from = ball.last
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { part }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	params.CollisionGroup = part.CollisionGroup
	local hit = workspace:Raycast(from, part.Position - from, params)
	if hit then
		local velocity = part.AssemblyLinearVelocity
		local into = velocity:Dot(hit.Normal)
		if into < 0 then
			velocity -= hit.Normal * into * (1 + Config.Basketball.Elasticity)
		end
		part.CFrame = CFrame.new(hit.Position + hit.Normal * (part.Size.X / 2 + 0.05))
		part.AssemblyLinearVelocity = velocity
	end
	ball.last = part.Position
end

local function step(ball: Ball, dt: number)
	local cfg = Config.Basketball
	local part = ball.part
	if ball.holder then
		local hand = ball.hand
		if hand == nil or not hand:IsDescendantOf(workspace) then
			release(ball, part.Position, Vector3.zero) -- nhân vật mất hoặc thay tay mới
		end
		return
	end
	if part.Anchored then
		return
	end
	stopTunneling(ball)
	if part.Position.Y < ball.home.Position.Y - cfg.FallDepth then
		endLure(ball)
		goHome(ball)
		return
	end
	local velocity = part.AssemblyLinearVelocity
	local impact = (velocity - ball.velocity + Vector3.new(0, workspace.Gravity * dt, 0)).Magnitude
	local bounced = impact >= cfg.MinImpact and os.clock() - ball.bounceAt >= cfg.BounceGapSeconds
	ball.velocity = velocity
	if bounced then
		onBounce(ball, impact)
	end
	local lure = ball.lure
	if lure and stepLure(ball, lure, bounced, dt) then
		return
	end
	if ball.tossesLeft > 0 and os.clock() >= ball.tossAt and (bounced or velocity.Magnitude < 1) then
		toss(ball)
		return
	end
	-- Roblox không có ma sát lăn: tự hãm để bóng không lăn mãi
	if velocity.Magnitude > 0.05 then
		local keep = math.exp(-cfg.RollDrag * dt)
		ball.velocity = Vector3.new(velocity.X * keep, velocity.Y, velocity.Z * keep)
		part.AssemblyLinearVelocity = ball.velocity
		part.AssemblyAngularVelocity *= keep
	end
end

local function think()
	local cfg = Config.Basketball
	local allowed = hauntAllowed()
	if not allowed then -- hết đêm: đêm sau đếm lại từ đầu
		table.clear(throws)
		table.clear(lured)
	end
	for _, ball in balls do
		if ball.holder or ball.lure then
			continue
		end
		local p, distance = nearest(ball.part.Position)
		if ball.armed then
			local root = if p then rootOf(p) else nil
			if allowed and root and os.clock() >= ball.readyAt and distance <= cfg.HauntRange and distance >= cfg.HauntMinRange then
				haunt(ball, root.Position)
			end
		else
			local _, homeDistance = nearest(ball.home.Position)
			if distance > cfg.ResetRange and homeDistance > cfg.ResetRange then
				goHome(ball)
			end
		end
	end
end

local function addBall(part: BasePart)
	local cfg = Config.Basketball
	part.CustomPhysicalProperties = PhysicalProperties.new(cfg.Density, cfg.Friction, cfg.Elasticity, 1, 100)
	local modifier = Instance.new("PathfindingModifier")
	modifier.PassThrough = true -- quái không coi bóng là vật cản
	modifier.Parent = part
	table.insert(balls, {
		part = part,
		home = part.CFrame,
		armed = true,
		readyAt = 0,
		tossesLeft = 0,
		tossAt = 0,
		from = part.Position,
		to = part.Position,
		velocity = Vector3.zero,
		last = part.Position,
		bounceAt = 0,
		holder = nil,
		hand = nil,
		weld = nil,
		lure = nil,
	})
	CollectionService:AddTag(part, TAG)
end

local function debugCommand(p: Player, action: string?)
	if action == "home" then
		for _, ball in balls do
			endLure(ball)
			if ball.holder then
				release(ball, ball.home.Position, Vector3.zero)
			end
			goHome(ball)
			ball.readyAt = 0
		end
	elseif action == "lure" then
		lured[p.UserId] = nil
		throws[p.UserId] = Config.Basketball.LureThrows - 1
	elseif action == nil then
		local root = rootOf(p)
		local best: Ball? = nil
		local bestDistance = math.huge
		for _, ball in balls do
			local distance = if root then (root.Position - ball.part.Position).Magnitude else math.huge
			if ball.holder == nil and ball.lure == nil and distance < bestDistance then
				best, bestDistance = ball, distance
			end
		end
		if best and root then
			haunt(best, root.Position)
		end
	end
	for _, ball in balls do
		local holder = ball.holder
		print(
			`[Debug] {ball.part:GetFullName()}: {ball.part.Position}, chờ {ball.armed}, `
				.. `còn {ball.tossesLeft} lượt, {if holder then holder.Name else "không ai"} cầm, nhử {ball.lure ~= nil}, `
				.. `{p.Name} đã ném {throws[p.UserId] or 0} lần, đã bị hù {lured[p.UserId] == true}`
		)
	end
end

function BasketballService.Init(s: { [string]: any })
	services = s
end

function BasketballService.Start()
	services.InteractionService.Register(TAG, {
		HoldSeconds = 0,
		MaxDistance = Config.Basketball.PickupRange,
		Text = "Pick up ball",
		CanUse = function(p: Player, _target: Instance): boolean
			return ballOf(p) == nil
		end,
		OnComplete = function(p: Player, target: Instance)
			for _, ball in balls do
				if ball.part == target then
					pickUp(p, ball)
				end
			end
		end,
	})
	for _, inst in workspace:GetDescendants() do
		if inst:IsA("BasePart") and inst.Name == BALL_NAME then
			addBall(inst)
		end
	end

	Net.OnServer("BallAction", letGo)
	services.PlayerState.Changed:Connect(function(p: Player, _old: string, new: string)
		if new ~= "Alive" then
			letGo(p, false)
		end
	end)
	Players.PlayerRemoving:Connect(function(p: Player)
		letGo(p, false)
	end)
	services.DebugService.Register("ball", debugCommand)

	RunService.Heartbeat:Connect(function(dt: number)
		for _, ball in balls do
			step(ball, dt)
		end
	end)
	print(`[BasketballService] {#balls} quả bóng rổ`)
	while true do
		task.wait(TICK_SECONDS)
		think()
	end
end

return BasketballService
