--!strict
-- Âm của người chơi, chạy trên client (phát qua Controllers/Presentation/Audio):
--   - Giữ E xong: InteractId của mình về "" khi đã qua InteractEnd (huỷ thì về "" trước InteractEnd)
--     → Mot_GiuE_Xong 2D. Mini game không tính: lúc hết giờ hay thất bại, server cũng xoá InteractId
--     như lúc xong, client không phân biệt được.
--   - Thở gấp: Stamina < BREATH_ON thì phát Than_ThoGap lặp; hồi lên trên BREATH_OFF (hoặc Dead) thì tắt dần.
--   - Nhịp tim: quái (Model con trực tiếp của Workspace có Attribute Kind) càng gần càng to, xa hơn HEART_FAR thì tắt.
--   - Bước chân: mọi nhân vật trong STEP_RANGE quanh camera. Mỗi bước phát một lần âm 3D theo vật liệu sàn
--     (AudioDefs.Footsteps), nhịp theo MoveMode (Walk / Run / Slow); Crawl và Downed thì im.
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
local HEART_FAR = 60 -- stud: xa hơn thì tắt
local HEART_CHECK = 0.2
local HEART_FADE = 0.5
local STEP_RANGE = 60 -- stud quanh camera: xa hơn thì không tính bước chân
local MIN_STEP_SPEED = 1.5 -- stud/giây theo phương ngang
local R6_LEG_HEIGHT = 2
local STEP_INTERVAL: { [string]: number } = { Walk = 0.45, Run = 0.3, Slow = 0.65 }
local STEP_VOLUME: { [string]: number } = { Walk = 1, Run = 1.3, Slow = 0.45 }
local STEP_CUT_FADE = 0.08 -- giây: bước mới cắt đuôi bước cũ của cùng người

local PlayerAudio = {}

local player = Players.LocalPlayer
local breath: Audio.Handle? = nil
local heart: Audio.Handle? = nil
local stepTimers: { [Player]: number } = {}
local lastSteps: { [Player]: Audio.Handle } = {}
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true


-- Vật có InteractId này có phát âm "giữ E xong" không (cửa thì không)
local function doneSoundOf(id: string): boolean
	for _, instance in CollectionService:GetTagged("Interactable") do
		if instance:GetAttribute("InteractId") == id then
			return instance:GetAttribute("InteractDoneSound") ~= false
		end
	end
	return true
end

-- Giữ E xong

local function watchHoldDone()
	local lastId = player:GetAttribute("InteractId")
	local lastDoneSound = true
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