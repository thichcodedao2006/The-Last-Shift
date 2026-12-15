--!strict
-- Âm của người chơi, chạy trên client (phát qua Controllers/Presentation/Audio):
--   - Giữ E xong: InteractId của mình về "" khi đã qua InteractEnd (huỷ thì về "" trước InteractEnd)
--     → Mot_GiuE_Xong 2D. Mini game không tính: lúc hết giờ hay thất bại, server cũng xoá InteractId
--     như lúc xong, client không phân biệt được.
--   - Thở gấp: Stamina < BREATH_ON thì phát Than_ThoGap lặp; hồi lên trên BREATH_OFF (hoặc Dead) thì tắt dần.
--   - Nhịp tim: quái (Model con trực tiếp của Workspace có Attribute Kind) càng gần càng to, xa hơn HEART_FAR thì tắt.
--   - Bước chân: mọi nhân vật trong STEP_RANGE quanh camera. Mỗi bước phát một lần âm 3D theo vật liệu sàn
--     (AudioDefs.Footsteps), nhịp theo MoveMode (Walk / Run / Slow); Crawl và Downed thì im.
--   - Chìa leng keng: người đang mang chìa của task (Player.TaskCarry có "Chia:") thì cứ KEY_EVERY bước chân
--     lại kêu AudioDefs.Carry.Key một lần, 3D tại người đó (vd mang chìa kho 30 từ tủ 42 sang kho).
-- Phải tắt âm nhân vật mặc định của Roblox (LocalScript rỗng tên RbxCharacterSounds trong
-- StarterPlayerScripts), không thì bước chân nghe đôi.
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AudioDefs = require(ReplicatedStorage.Shared.Defs.AudioDefs)
local Audio = require(script.Parent.Audio)

local HOLD_DONE_GRACE = 0.15 -- giây: xoá sớm hơn InteractEnd chừng này vẫn tính là xong (lệch đồng hồ)
local BREATH_ON = 0.25
local BREATH_OFF = 0.6
local BREATH_FADE = 1
local HEART_NEAR = 15 -- stud: gần hơn thì to nhất
local HEART_FAR = 70 -- stud: xa hơn thì tắt (60 → 70, Thành 02/12)
local HEART_CHECK = 0.2
local HEART_FADE = 0.5
local STEP_RANGE = 60 -- stud quanh camera: xa hơn thì không tính bước chân
local MIN_STEP_SPEED = 1.5 -- stud/giây theo phương ngang
local R6_LEG_HEIGHT = 2
local STEP_INTERVAL: { [string]: number } = { Walk = 0.45, Run = 0.3, Slow = 0.65 }
local STEP_VOLUME: { [string]: number } = { Walk = 1, Run = 1.3, Slow = 0.45 }
local STEP_CUT_FADE = 0.08 -- giây: bước mới cắt đuôi bước cũ của cùng người
local START_CUT_FADE = 0.12 -- giây: thả E giữa chừng thì tắt âm bắt đầu nhanh cỡ này
local KEY_EVERY = 3 -- bước chân: mang chìa thì cứ bấy nhiêu bước kêu leng keng một lần

local PlayerAudio = {}

local player = Players.LocalPlayer
local breath: Audio.Handle? = nil
local heart: Audio.Handle? = nil
local stepTimers: { [Player]: number } = {}
local lastSteps: { [Player]: Audio.Handle } = {}
local keySteps: { [Player]: number } = {} -- đếm bước từ lần leng keng trước
local lastKeys: { [Player]: Audio.Handle } = {}
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true


-- Vật có InteractId này có phát "ting" lúc giữ E xong không. Mặc định không.
-- Bật theo loại: DoneSound = true khi Register. Riêng một vật: Attribute AmXong = true (bật) / false (tắt).
local function doneSoundOf(id: string): boolean
	for _, instance in CollectionService:GetTagged("Interactable") do
		if instance:GetAttribute("InteractId") == id then
			local own = instance:GetAttribute("AmXong")
			if typeof(own) == "boolean" then
				return own
			end
			return instance:GetAttribute("InteractDoneSound") == true
		end
	end
	return false
end

-- Giữ E xong

local function watchHoldDone()
	local lastId = player:GetAttribute("InteractId")
	local lastDoneSound = false
	local lastEnd = 0
	local lastMinigame = false
	player:GetAttributeChangedSignal("InteractEnd"):Connect(function()
		local value = player:GetAttribute("InteractEnd")
		if typeof(value) == "number" and value > 0 then
			lastEnd = value
		end
	end)
	player:GetAttributeChangedSignal("InteractMinigame"):Connect(function()
		local value = player:GetAttribute("InteractMinigame")
		if typeof(value) == "string" and value ~= "" then
			lastMinigame = true
		end
	end)
	player:GetAttributeChangedSignal("InteractId"):Connect(function()
		local id = player:GetAttribute("InteractId")
		local was = lastId
		lastId = id
		if typeof(id) == "string" and id ~= "" then
			lastDoneSound = doneSoundOf(id) -- vừa bắt đầu giữ: nhớ vật này có phát âm xong không
			return
		end
		local held = typeof(was) == "string" and was ~= ""
		if held and lastDoneSound and not lastMinigame and lastEnd > 0
			and workspace:GetServerTimeNow() >= lastEnd - HOLD_DONE_GRACE then
			Audio.Play2D("Mot_GiuE_Xong")
		end
		lastEnd = 0
		lastMinigame = false
	end)
end

-- Bắt đầu giữ E: âm theo vật (rút chìa xe, mở khoá cửa). Nghe với mọi người chơi, 3D tại vật.

local function interactableOf(id: string): Instance?
	for _, instance in CollectionService:GetTagged("Interactable") do
		if instance:GetAttribute("InteractId") == id then
			return instance
		end
	end
	return nil
end

-- Model tag Door chứa vật (hoặc chính vật)
local function doorOf(instance: Instance?): Instance?
	local node = instance
	while node and node ~= workspace do
		if CollectionService:HasTag(node, "Door") then
			return node
		end
		node = node.Parent
	end
	return nil
end

local function startSoundOf(instance: Instance): string?
	local own = instance:GetAttribute("AmBatDau")
	if typeof(own) == "string" then
		return if own ~= "" then own else nil
	end
	if not CollectionService:HasTag(instance, "TaskNode") then
		return nil
	end
	-- Node mở cửa có chìa: KeyId khớp cửa mà Vat trỏ tới, cửa còn khoá
	-- Node có chìa (KeyId):
	--   vật không phải cửa (bảng tin, tủ chìa) → bước lấy chìa
	--   vật là cửa đang khoá cùng KeyId → mở khoá; cửa đang mở (bước khoá phòng) → không kêu ở đây
	local key = instance:GetAttribute("KeyId")
	local vat = instance:FindFirstChild("Vat")
	if typeof(key) == "string" and vat and vat:IsA("ObjectValue") and vat.Value then
		local door = doorOf(vat.Value)
		if door == nil then
			return AudioDefs.InteractStart.LayChia
		end
		if door:GetAttribute("Locked") == true and door:GetAttribute("KeyId") == key then
			return AudioDefs.InteractStart.MoKhoa
		end
	end
	local nhom = instance:GetAttribute("Nhom")
	return if typeof(nhom) == "string" then AudioDefs.InteractStart.ByNhom[nhom] else nil
end

local function positionOf(instance: Instance): Vector3?
	if instance:IsA("BasePart") then
		return instance.Position
	elseif instance:IsA("PVInstance") then
		return instance:GetPivot().Position
	end
	return nil
end

local function watchHoldStart(p: Player)
	local handle: Audio.Handle? = nil
	local looping = false -- âm bắt đầu là âm lặp (AudioDefs Looping): xong hay huỷ đều phải tắt
	local endsAt = 0 -- InteractEnd của lượt giữ hiện tại (server ghi cùng lúc với InteractId)
	p:GetAttributeChangedSignal("InteractEnd"):Connect(function()
		local value = p:GetAttribute("InteractEnd")
		if typeof(value) == "number" and value > 0 then
			endsAt = value
		end
	end)
	p:GetAttributeChangedSignal("InteractId"):Connect(function()
		local id = p:GetAttribute("InteractId")
		if typeof(id) ~= "string" or id == "" then
			-- InteractId về "": trước InteractEnd là bị huỷ (thả E, đi ra xa, bị bắt…) → ngắt âm.
			-- Xong đủ giờ thì để âm chạy hết.
			if handle and (looping or endsAt == 0 or workspace:GetServerTimeNow() < endsAt - HOLD_DONE_GRACE) then
				handle:Stop(START_CUT_FADE)
			end
			handle = nil
			looping = false
			endsAt = 0
			return
		end
		if handle then
			handle:Stop(START_CUT_FADE) -- lượt cũ còn kêu (hiếm): cắt trước khi phát lượt mới
			handle = nil
		end
		local instance = interactableOf(id)
		if instance == nil then
			return -- vật chưa tải tới máy này (StreamingEnabled): ở xa, khỏi nghe
		end
		local sound = startSoundOf(instance)
		local position = positionOf(instance)
		if sound and position then
			local def = AudioDefs.Sounds[sound]
			looping = def ~= nil and def.Looping == true
			handle = Audio.PlayAt(sound, position)
		end
	end)
end

-- Xong một bước task: node (tag TaskNode) có Attribute AmKhiXong = "<id>" thì phát âm 3D tại node khi
-- TaskService ghi Done = true (node đang Active). Âm lặp (Looping trong AudioDefs) thì gắn trên node và giữ tới
-- khi Done về false, node hết Active (sang đêm mới) hoặc node rời máy này (streaming). Ví dụ Đêm 2:
-- máy phát A1 xong thì kêu Vat_MayPhat tới hết đêm; phát lệnh A3 xong thì loa Mot_LoaThongBao.
-- (Khác AmXong: AmXong là boolean bật/tắt tiếng "ting" 2D khi giữ E xong, xem doneSoundOf.)
local stepLoops: { [Instance]: Audio.Handle } = {}
local stepWatched: { [Instance]: boolean } = {}

local function stopStepLoop(node: Instance)
	local loop = stepLoops[node]
	if loop then
		loop:Stop(0.5)
		stepLoops[node] = nil
	end
end

local function watchStepDone(node: Instance)
	if stepWatched[node] or not node:IsA("BasePart") then
		return
	end
	stepWatched[node] = true
	local function isDone(): boolean
		return node:GetAttribute("Active") == true and node:GetAttribute("Done") == true
	end
	local function soundId(): string?
		local id = node:GetAttribute("AmKhiXong")
		return if typeof(id) == "string" and id ~= "" then id else nil
	end
	local function startLoop(id: string)
		if stepLoops[node] == nil then
			local handle = Audio.Attach(id, node)
			if handle then
				stepLoops[node] = handle
			end
		end
	end
	local wasDone = isDone()
	-- vào máy này khi bước đã xong (vào muộn, streaming): âm lặp vẫn phải kêu, âm một lần thì thôi
	local first = soundId()
	if wasDone and first and AudioDefs.Sounds[first] and AudioDefs.Sounds[first].Looping then
		startLoop(first)
	end
	local function refresh()
		local done = isDone()
		local id = soundId()
		if done and not wasDone and id then
			local def = AudioDefs.Sounds[id]
			if def and def.Looping then
				startLoop(id)
			elseif def then
				Audio.PlayAt(id, (node :: BasePart).Position)
			end
		elseif not done then
			stopStepLoop(node)
		end
		wasDone = done
	end
	node:GetAttributeChangedSignal("Done"):Connect(refresh)
	node:GetAttributeChangedSignal("Active"):Connect(refresh)
end

-- Tải sẵn file âm của node task (AmBatDau, AmKhiXong) để lần bấm đầu không phải chờ tải file.
-- Mỗi file một AudioPlayer không nối dây, nằm im trong SoundService: engine tải và giữ trong bộ nhớ đệm.
local warmFolder: Folder? = nil
local warmed: { [string]: boolean } = {}

local function warmTaskSound(id: unknown)
	if typeof(id) ~= "string" or id == "" or warmed[id] then
		return
	end
	local def = AudioDefs.Sounds[id]
	if def == nil then
		return
	end
	warmed[id] = true
	local folder = warmFolder
	if folder == nil then
		local f = Instance.new("Folder")
		f.Name = "TaskSoundsWarm"
		f.Parent = game:GetService("SoundService")
		folder = f
		warmFolder = f
	end
	local assets = if typeof(def.Asset) == "table" then def.Asset else { def.Asset }
	for _, asset in assets :: { string } do
		if asset ~= "" then
			local warm = Instance.new("AudioPlayer")
			warm.Name = id
			warm.Asset = asset
			warm.Parent = folder
		end
	end
end

local function warmNode(node: Instance)
	warmTaskSound(node:GetAttribute("AmBatDau"))
	warmTaskSound(node:GetAttribute("AmKhiXong"))
end

local function watchStepSounds()
	for _, node in CollectionService:GetTagged("TaskNode") do
		watchStepDone(node)
		warmNode(node)
	end
	CollectionService:GetInstanceAddedSignal("TaskNode"):Connect(warmNode)
	CollectionService:GetInstanceAddedSignal("TaskNode"):Connect(watchStepDone)
	CollectionService:GetInstanceRemovedSignal("TaskNode"):Connect(function(node: Instance)
		stopStepLoop(node)
		stepWatched[node] = nil
	end)
end

-- Mở mini game: server ghi InteractMinigame khi nhận lượt bấm E vào vật có mini game → "ting" 2D cho mình
local function watchMinigameOpen()
	local last = player:GetAttribute("InteractMinigame")
	player:GetAttributeChangedSignal("InteractMinigame"):Connect(function()
		local kind = player:GetAttribute("InteractMinigame")
		local was = last
		last = kind
		if typeof(kind) == "string" and kind ~= "" and kind ~= was then
			Audio.Play2D(AudioDefs.InteractStart.MinigameOpen)
		end
	end)
end

-- Đèn pin: bật/tắt theo Attribute FlashlightOn (FlashlightService ghi).
-- Chập khi bị dí, chớp khi pin yếu không đổi Attribute này nên không kêu.

local function headPosition(p: Player): Vector3?
	local character = p.Character
	local head = character and character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head.Position
	end
	return nil
end

local function watchFlashlight(p: Player)
	local last = p:GetAttribute("FlashlightOn")
	p:GetAttributeChangedSignal("FlashlightOn"):Connect(function()
		local on = p:GetAttribute("FlashlightOn")
		local was = last
		last = on
		if typeof(on) ~= "boolean" or typeof(was) ~= "boolean" or on == was then
			return -- lần ghi đầu lúc vào game: không kêu
		end
		local position = headPosition(p)
		if position then
			Audio.PlayAt(if on then AudioDefs.Flashlight.On else AudioDefs.Flashlight.Off, position)
		end
	end)
end

-- Chỗ trốn: State đổi sang / khỏi "Hiding" (HidingService). Chỗ trốn là vật người đó vừa giữ E.

local function hidingSoundOf(spot: Instance, entering: boolean): string?
	local own = spot:GetAttribute(if entering then "AmVao" else "AmRa")
	if typeof(own) == "string" then
		return if own ~= "" then own else nil
	end
	local kind = spot:GetAttribute("Kind")
	if typeof(kind) ~= "string" then
		return nil
	end
	local list = if entering then AudioDefs.Hiding.Enter else AudioDefs.Hiding.Exit
	return list[kind]
end

local function playHiding(spot: Instance, entering: boolean)
	local sound = hidingSoundOf(spot, entering)
	local position = positionOf(spot)
	if sound and position then
		Audio.PlayAt(sound, position)
	end
end

local function watchHiding(p: Player)
	local lastTarget: Instance? = nil -- vật người này giữ E gần nhất
	local spot: Instance? = nil -- chỗ đang trốn
	local lastState = p:GetAttribute("State")
	p:GetAttributeChangedSignal("InteractId"):Connect(function()
		local id = p:GetAttribute("InteractId")
		if typeof(id) == "string" and id ~= "" then
			lastTarget = interactableOf(id)
		end
	end)
	p:GetAttributeChangedSignal("State"):Connect(function()
		local state = p:GetAttribute("State")
		local was = lastState
		lastState = state
		if state == "Hiding" and was ~= "Hiding" then
			if lastTarget and CollectionService:HasTag(lastTarget, "HidingSpot") then
				spot = lastTarget
				playHiding(lastTarget, true)
			end
		elseif was == "Hiding" and state ~= "Hiding" then
			local from = spot
			spot = nil
			if from and state == "Alive" then -- ra tủ (tự ra hoặc bị đẩy ra sau 60 giây)
				playHiding(from, false)
			end
		end
	end)
end

-- Thở gấp

local function refreshBreath()
	local stamina = player:GetAttribute("Stamina")
	local dead = player:GetAttribute("State") == "Dead"
	if breath == nil then
		if not dead and typeof(stamina) == "number" and stamina < BREATH_ON then
			breath = Audio.Play2D("Than_ThoGap")
		end
	elseif dead or (typeof(stamina) == "number" and stamina > BREATH_OFF) then
		(breath :: Audio.Handle):Stop(BREATH_FADE)
		breath = nil
	end
end

-- Nhịp tim

local function nearestMonster(origin: Vector3): number
	local best = math.huge
	for _, child in workspace:GetChildren() do
		if child:IsA("Model") and typeof(child:GetAttribute("Kind")) == "string" then
			local root = child:FindFirstChild("HumanoidRootPart")
			local pos = if root and root:IsA("BasePart") then root.Position else child:GetPivot().Position
			best = math.min(best, (pos - origin).Magnitude)
		end
	end
	return best
end

local function refreshHeart()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local scale = 0
	if player:GetAttribute("State") ~= "Dead" then
		local distance = nearestMonster(camera.CFrame.Position)
		scale = math.clamp((HEART_FAR - distance) / (HEART_FAR - HEART_NEAR), 0, 1)
	end
	if scale > 0 then
		if heart == nil then
			heart = Audio.Play2D("Than_NhipTim")
		end
		if heart then
			heart:SetVolume(scale)
		end
	elseif heart then
		heart:Stop(HEART_FADE)
		heart = nil
	end
end

-- Bước chân

local function groundMaterial(root: BasePart, humanoid: Humanoid): Enum.Material?
	local legs = if humanoid.RigType == Enum.HumanoidRigType.R15 then humanoid.HipHeight else R6_LEG_HEIGHT
	local depth = legs + root.Size.Y / 2 + 1
	local result = workspace:Raycast(root.Position, Vector3.new(0, -depth, 0), rayParams)
	return if result then result.Material else nil -- không chạm sàn: đang rơi hoặc nhảy
end

local function updateSteps(dt: number)
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local origin = camera.CFrame.Position
	local characters: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(characters, p.Character)
		end
	end
	rayParams.FilterDescendantsInstances = characters

	for _, p in Players:GetPlayers() do
		local character = p.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		local mode = p:GetAttribute("MoveMode")
		local modeName = if typeof(mode) == "string" then mode else "Walk"
		local interval = STEP_INTERVAL[modeName] -- Crawl không có trong bảng: im
		if root == nil or not root:IsA("BasePart") or humanoid == nil or interval == nil
			or p:GetAttribute("State") == "Downed"
			or (root.Position - origin).Magnitude > STEP_RANGE then
			stepTimers[p] = nil
			continue
		end
		local velocity = root.AssemblyLinearVelocity
		if Vector3.new(velocity.X, 0, velocity.Z).Magnitude < MIN_STEP_SPEED then
			stepTimers[p] = nil
			continue
		end
		local timer = (stepTimers[p] or interval * 0.5) + dt -- bước đầu tiên đến sau nửa nhịp
		if timer < interval then
			stepTimers[p] = timer
			continue
		end
		stepTimers[p] = 0
		local material = groundMaterial(root, humanoid)
		if material then
			local id = AudioDefs.Footsteps[material.Name] or AudioDefs.Footsteps.Default
			local previous = lastSteps[p]
			if previous then
				previous:Stop(STEP_CUT_FADE) -- file bước dài hơn nhịp chân: không để các bước chồng lên nhau
			end
			local handle = Audio.Attach(id, root)
			if handle then
				handle:SetVolume(STEP_VOLUME[modeName] or 1)
			end
			if handle ~= nil then
                lastSteps[p] = handle
            end
			-- Đang mang chìa của task: leng keng theo nhịp bước
			local carry = p:GetAttribute("TaskCarry")
			if typeof(carry) == "string" and string.find(carry, "Chia:", 1, true) then
				local n = (keySteps[p] or KEY_EVERY - 1) + 1 -- bước đầu sau khi cầm chìa kêu luôn
				if n >= KEY_EVERY then
					n = 0
					local previous = lastKeys[p]
					if previous then
						previous:Stop(0.15)
					end
					local key = Audio.Attach(AudioDefs.Carry.Key, root)
					if key then
						lastKeys[p] = key
					end
				end
				keySteps[p] = n
			else
				keySteps[p] = nil
			end
		end
	end
end


-- Âm nhân vật mặc định của Roblox: các Sound tên dưới đây trong HumanoidRootPart.
-- Xóa trên client cho mọi nhân vật, kể cả Sound được tạo sau (đổi nhân vật, stream vào).
-- RbxCharacterSounds rỗng vẫn giữ; đây là lớp chặn thêm cho chắc.
local DEFAULT_SOUNDS: { [string]: boolean } = {
	Climbing = true,
	Died = true,
	FreeFalling = true,
	GettingUp = true,
	Jumping = true,
	Landing = true,
	Running = true,
	Splash = true,
	Swimming = true,
}

local function silenceDefault(object: Instance)
	local parent = object.Parent
	if object:IsA("Sound") and DEFAULT_SOUNDS[object.Name] and parent and parent.Name == "HumanoidRootPart" then
		task.defer(object.Destroy, object) -- defer: không xóa ngay giữa lúc engine đang gắn vào
	end
end

local function watchCharacter(character: Model)
	for _, descendant in character:GetDescendants() do
		silenceDefault(descendant)
	end
	character.DescendantAdded:Connect(silenceDefault)
end

local function watchPlayer(p: Player)
	if p.Character then
		watchCharacter(p.Character)
	end
	p.CharacterAdded:Connect(watchCharacter)
end



function PlayerAudio.Start()

    for _, p in Players:GetPlayers() do
		watchPlayer(p)
	end
	Players.PlayerAdded:Connect(watchPlayer)

	for material, id in AudioDefs.Footsteps do
		if AudioDefs.Sounds[id] == nil then
			warn(`[PlayerAudio] AudioDefs.Footsteps.{material} dùng "{id}" nhưng Sounds không có id này`)
		end
	end

	watchHoldDone()
	watchMinigameOpen()
	watchStepSounds()
	for _, id in { AudioDefs.InteractStart.LayChia, AudioDefs.InteractStart.MinigameOpen } do
		if AudioDefs.Sounds[id] == nil then
			warn(`[PlayerAudio] AudioDefs.InteractStart dùng "{id}" nhưng Sounds không có id này`)
		end
	end
	for _, p in Players:GetPlayers() do
		watchHoldStart(p)
	end
	Players.PlayerAdded:Connect(watchHoldStart)
	if AudioDefs.Sounds[AudioDefs.InteractStart.MoKhoa] == nil then
		warn(`[PlayerAudio] AudioDefs.InteractStart.MoKhoa dùng "{AudioDefs.InteractStart.MoKhoa}" nhưng Sounds không có id này`)
	end
	for nhom, id in AudioDefs.InteractStart.ByNhom do
		if AudioDefs.Sounds[id] == nil then
			warn(`[PlayerAudio] AudioDefs.InteractStart.ByNhom.{nhom} dùng "{id}" nhưng Sounds không có id này`)
		end
	end
	for _, p in Players:GetPlayers() do
		watchFlashlight(p)
		watchHiding(p)
	end
	Players.PlayerAdded:Connect(function(p: Player)
		watchFlashlight(p)
		watchHiding(p)
	end)
	for _, id in { AudioDefs.Flashlight.On, AudioDefs.Flashlight.Off } do
		if AudioDefs.Sounds[id] == nil then
			warn(`[PlayerAudio] AudioDefs.Flashlight dùng "{id}" nhưng Sounds không có id này`)
		end
	end
	for _, list in { AudioDefs.Hiding.Enter, AudioDefs.Hiding.Exit } do
		for kind, id in list do
			if AudioDefs.Sounds[id] == nil then
				warn(`[PlayerAudio] AudioDefs.Hiding ({kind}) dùng "{id}" nhưng Sounds không có id này`)
			end
		end
	end
	player:GetAttributeChangedSignal("Stamina"):Connect(refreshBreath)
	player:GetAttributeChangedSignal("State"):Connect(refreshBreath)
	refreshBreath()

	Players.PlayerRemoving:Connect(function(p: Player)
		stepTimers[p] = nil
        lastSteps[p] = nil
	end)

	local heartTimer = 0
	RunService.Heartbeat:Connect(function(dt: number)
		updateSteps(dt)
		heartTimer += dt
		if heartTimer >= HEART_CHECK then
			heartTimer = 0
			refreshHeart()
		end
	end)
end

return PlayerAudio