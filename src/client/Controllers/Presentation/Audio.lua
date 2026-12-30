--!strict
-- Phát âm bằng Audio API mới: AudioPlayer → Wire → AudioEmitter (3D) hoặc AudioDeviceOutput (2D).
--   - Âm 3D nghe qua Camera.AudioListener mà engine tự tạo (SoundService.DefaultListenerLocation = Camera).
--     Không tạo listener thứ hai: sẽ nghe đôi.
--   - Âm 2D (UI, stinger) nối thẳng vào SoundService.AudioDeviceOutput mà listener đang dùng.
--   - Quái (Model trong Workspace có Attribute Kind): tự gắn âm lặp lên HumanoidRootPart theo AIState,
--     đổi âm khi AIState đổi, dọn khi quái rời Workspace (bị cất lúc Suppressed, bị xóa) hoặc
--     HumanoidRootPart bị streaming gỡ.
--   - Mình vừa bị dí (Attribute ChasedBy từ "" sang mã quái): phát ChaseStinger 2D. File stinger tải sẵn lúc vào game
--     để quái vừa phát hiện và bắt đầu dí là kêu ngay, không chờ tải file lần đầu.
-- id chưa có Asset thì bỏ qua và cảnh báo một lần (xem Shared/Defs/AudioDefs).
-- API:
--   Audio.Play2D(id) → Handle?             âm không vị trí (UI, stinger)
--   Audio.PlayAt(id, position) → Handle?   âm 3D một lần tại một điểm
--   Audio.Attach(id, parent) → Handle?     âm 3D gắn trên BasePart/Attachment, đi theo vật
--   Audio.SetGroupVolume(group, v), Audio.GetGroupVolume(group)
--   Audio.Preload(ids)                     tải sẵn file của các âm này (giọng thoại) để lúc phát không trễ
--   Audio.WarmStinger(id)                  tải sẵn âm 2D lúc vào game (gọi trước Start cũng được)
--   Audio.Speak(text, voice, scale) → Handle?  giọng máy đọc câu chữ (StoryDefs.Voices), không vị trí
--   Audio.PrepareSpeech(text, voice)      tạo sẵn giọng cho câu sắp đọc (Roblox giới hạn 1 + 6 × số người, câu mỗi phút)
--   Audio.PlayStinger(id)                  phát âm 2D đã tải sẵn ngay lập tức (chưa tải xong thì như Play2D)
--   Handle:Stop(fade?), Handle:SetVolume(scale), Handle:IsPlaying()
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local AudioDefs = require(ReplicatedStorage.Shared.Defs.AudioDefs)
local StoryDefs = require(ReplicatedStorage.Shared.Defs.StoryDefs)
local Trove = require(ReplicatedStorage.Shared.Util.Trove)

type Sound = AudioDefs.Sound
type Voice = StoryDefs.Voice

export type Handle = {
	Stop: (self: Handle, fade: number?) -> (),
	SetVolume: (self: Handle, scale: number) -> (), -- hệ số nhân thêm, 1 = đúng như AudioDefs
	Seek: (self: Handle, position: number) -> (), -- tua tới giây này của file
	IsPlaying: (self: Handle) -> boolean,
	IsAlive: (self: Handle) -> boolean, -- true cả khi đang tải lẫn đang phát; false khi đã kết thúc hoặc bị dừng
}

-- Một âm đang phát: giữ lại để SetGroupVolume chỉnh âm lượng
type Live = { player: AudioPlayer, def: Sound, scale: number }

local Audio = {}

local SPEECH_WAIT = 3 -- giây: giọng máy tạo lâu hơn thế thì bỏ, chữ đã qua rồi
local FADE_SECONDS = 0.3 -- đổi âm lặp của quái: nhỏ dần âm cũ trong bấy nhiêu giây
local LOAD_TIMEOUT = 10 -- giây: file chưa tải xong thì cảnh báo và dọn
local OUTPUT_WAIT = 5 -- giây: chờ engine tạo SoundService.AudioDeviceOutput
local DEFAULT_GROUP = "SFX"

local player = Players.LocalPlayer
local warned: { [string]: boolean } = {}
local groupVolume: { [string]: number } = table.clone(AudioDefs.GroupVolumes)
local live: { [Live]: boolean } = {}
local speech: { [string]: AudioTextToSpeech } = {} -- câu đã tạo giọng sẵn, chờ đọc
local deviceOutput: AudioDeviceOutput? = nil
local monsterTroves: { [Model]: Trove.Trove } = {}
local pendingKind: { [Model]: RBXScriptConnection } = {}

local function warnOnce(key: string, message: string)
	if warned[key] then
		return
	end
	warned[key] = true
	warn(message)
end

-- Thông số và file của id; nil nếu không có id hoặc chưa có Asset
local function resolve(id: string): (Sound?, string?)
	local def = AudioDefs.Sounds[id]
	if def == nil then
		warnOnce(`id:{id}`, `[Audio] Không có âm "{id}" trong AudioDefs.Sounds`)
		return nil, nil
	end
	local asset: string
	if typeof(def.Asset) == "table" then
		local list = def.Asset :: { string }
		asset = if #list > 0 then list[math.random(#list)] else ""
	else
		asset = def.Asset :: string
	end
	if asset == "" then
		warnOnce(`empty:{id}`, `[Audio] Âm "{id}" chưa có Asset, bỏ qua`)
		return nil, nil
	end
	return def, asset
end

local function volumeOf(entry: Live): number
	local group = entry.def.Group or DEFAULT_GROUP
	local volume = groupVolume[group]
	if volume == nil then
		warnOnce(`group:{group}`, `[Audio] Nhóm "{group}" không có trong AudioDefs.GroupVolumes, tính là 1`)
		volume = 1
	end
	return (entry.def.Volume or 1) * entry.scale * volume * (groupVolume.Master or 1)
end

-- Đầu ra loa mà Camera.AudioListener đang nối tới. Engine tạo sẵn; chưa có (hiếm) thì tự tạo.
local function getOutput(): AudioDeviceOutput
	local output = deviceOutput
	if output and output.Parent then
		return output
	end
	local found = SoundService:FindFirstChildWhichIsA("AudioDeviceOutput")
	if found == nil then
		found = Instance.new("AudioDeviceOutput")
		found.Parent = SoundService
	end
	deviceOutput = found
	return found :: AudioDeviceOutput
end

local function connect(source: Instance, target: Instance)
	local wire = Instance.new("Wire")
	wire.SourceInstance = source
	wire.TargetInstance = target
	wire.Parent = source
end

local function newEntry(def: Sound, asset: string, parent: Instance): Live
	local audioPlayer = Instance.new("AudioPlayer")
	audioPlayer.Asset = asset
	audioPlayer.Looping = def.Looping == true
	local region = def.Region
	if region then
		audioPlayer.PlaybackRegion = NumberRange.new(region[1], region[2])
	end
	local lo, hi = def.PitchMin, def.PitchMax
	if lo and hi then
		audioPlayer.PlaybackSpeed = lo + math.random() * (hi - lo)
	end
	local entry: Live = { player = audioPlayer, def = def, scale = 1 }
	audioPlayer.Volume = volumeOf(entry)
	audioPlayer.Destroying:Connect(function()
		live[entry] = nil
	end)
	audioPlayer.Parent = parent
	live[entry] = true
	return entry
end

-- Phát khi file tải xong. Quá LOAD_TIMEOUT chưa xong thì cảnh báo và dọn. Âm một lần tự dọn khi phát hết.
local function playWhenReady(id: string, entry: Live, root: Instance)
	local audioPlayer = entry.player
	if not audioPlayer.Looping then
		audioPlayer.Ended:Once(function()
			root:Destroy()
		end)
	end
	if audioPlayer.IsReady then
		audioPlayer:Play()
		return
	end
	local connection: RBXScriptConnection
	connection = audioPlayer:GetPropertyChangedSignal("IsReady"):Connect(function()
		if audioPlayer.IsReady then
			connection:Disconnect()
			audioPlayer:Play()
		end
	end)
	task.delay(LOAD_TIMEOUT, function()
		connection:Disconnect()
		if audioPlayer.IsReady or not audioPlayer:IsDescendantOf(game) then
			return
		end
		warnOnce(
			`load:{id}`,
			`[Audio] "{id}" không tải được {audioPlayer.Asset} sau {LOAD_TIMEOUT} giây (sai id, hoặc experience chưa có quyền dùng asset)`
		)
		root:Destroy()
	end)
end

local function makeHandle(entry: Live, root: Instance): Handle
	local handle = {}
	function handle.Stop(_self: any, fade: number?)
		live[entry] = nil -- không để SetGroupVolume ghi đè lúc đang nhỏ dần
		local audioPlayer = entry.player
		if fade and fade > 0 and audioPlayer.IsPlaying and audioPlayer:IsDescendantOf(game) then
			local tween = TweenService:Create(audioPlayer, TweenInfo.new(fade), { Volume = 0 })
			tween.Completed:Once(function()
				root:Destroy()
			end)
			tween:Play()
		else
			root:Destroy()
		end
	end
	function handle.SetVolume(_self: any, scale: number)
		entry.scale = math.max(scale, 0)
		if live[entry] then
			entry.player.Volume = volumeOf(entry)
		end
	end
	-- Tua tới giây `position` của file (âm lặp nạp sẵn, cần kêu đúng lúc: BoardScrawlFx)
	function handle.Seek(_self: any, position: number)
		if entry.player:IsDescendantOf(game) then
			entry.player.TimePosition = position
		end
	end
	function handle.IsPlaying(_self: any): boolean
		return entry.player.IsPlaying and entry.player:IsDescendantOf(game)
	end
	function handle.IsAlive(_self: any): boolean
		return entry.player:IsDescendantOf(game)
	end
	return (handle :: any) :: Handle
end

-- Dựng AudioPlayer → Wire → AudioEmitter dưới parent. owner: vật dọn cùng âm (mặc định là emitter).
local function attachTo(id: string, def: Sound, asset: string, parent: Instance, owner: Instance?): Handle
	local emitter = Instance.new("AudioEmitter")
	emitter.Name = `Audio_{id}`
	local far = def.MaxDistance
	if far then
		local near = math.min(def.MinDistance or 0, far)
		emitter:SetDistanceAttenuation({ [0] = 1, [near] = 1, [far] = 0 })
	end
	local entry = newEntry(def, asset, emitter)
	connect(entry.player, emitter)
	emitter.Parent = parent
	local root = owner or emitter
	playWhenReady(id, entry, root)
	return makeHandle(entry, root)
end

-- Âm không vị trí (UI, stinger): nghe như nhau ở mọi hướng
function Audio.Play2D(id: string): Handle?
	local def, asset = resolve(id)
	if def == nil or asset == nil then
		return nil
	end
	local entry = newEntry(def, asset, SoundService)
	connect(entry.player, getOutput())
	playWhenReady(id, entry, entry.player)
	return makeHandle(entry, entry.player)
end

-- Giọng máy. Tạo giọng ngay lúc dựng; hỏng (quá giới hạn, mất mạng) thì ghi Attribute Failed, chỉ mất tiếng, chữ vẫn hiện
local function newSpeech(text: string, voice: Voice): AudioTextToSpeech
	local tts = Instance.new("AudioTextToSpeech")
	tts.Name = "Speech"
	tts.AutoLocalize = false
	tts.VoiceId = voice.VoiceId
	tts.Pitch = voice.Pitch or 0
	tts.Speed = voice.Speed or 1
	tts.Text = text
	tts.Parent = SoundService
	-- Giọng → hiệu ứng 1 → hiệu ứng 2 → … → loa. Hiệu ứng nằm trong tts nên dọn cùng tts
	local last: Instance = tts
	local effect = if voice.Effect then AudioDefs.VoiceEffects[voice.Effect] else nil
	if effect then
		for _, step in effect.Chain do
			local node = Instance.new(step.Class :: any) :: Instance
			for key, value in step.Set do
				(node :: any)[key] = value
			end
			node.Parent = tts
			connect(last, node)
			last = node
		end
	end
	connect(last, getOutput())
	task.spawn(function()
		local ok, status = pcall(function()
			return tts:LoadAsync()
		end)
		if not ok or status ~= Enum.AssetFetchStatus.Success then
			tts:SetAttribute("Failed", true)
			warnOnce("speech", `[Audio] Không tạo được giọng máy: {status}`)
		end
	end)
	return tts
end

local function speechKey(text: string, voice: Voice): string
	return `{voice.VoiceId}|{voice.Pitch or 0}|{text}`
end

function Audio.PrepareSpeech(text: string, voice: Voice)
	local key = speechKey(text, voice)
	if speech[key] == nil then
		speech[key] = newSpeech(text, voice)
	end
end

function Audio.Speak(text: string, voice: Voice, scale: number?): Handle?
	local key = speechKey(text, voice)
	local tts = speech[key]
	speech[key] = nil
	if tts == nil or tts:GetAttribute("Failed") == true then
		if tts then
			tts:Destroy()
		end
		tts = newSpeech(text, voice)
	end
	local entry: Live = { player = tts :: any, def = { Asset = "", Volume = voice.Volume }, scale = scale or 1 }
	tts.Volume = volumeOf(entry)
	live[entry] = true
	tts.Destroying:Connect(function()
		live[entry] = nil
	end)
	local effect = if voice.Effect then AudioDefs.VoiceEffects[voice.Effect] else nil
	tts.Ended:Once(function()
		task.wait(if effect then effect.Tail else 0) -- chờ tiếng vang tắt hẳn
		tts:Destroy()
	end)
	task.spawn(function()
		local giveUpAt = os.clock() + SPEECH_WAIT
		while not tts.IsLoaded and tts:GetAttribute("Failed") ~= true and os.clock() < giveUpAt do
			task.wait(0.05)
		end
		if not tts:IsDescendantOf(game) then
			return -- đã Stop trong lúc chờ
		end
		if tts.IsLoaded then
			tts:Play()
		else
			tts:Destroy()
		end
	end)
	return makeHandle(entry, tts)
end

-- Âm 3D gắn trên BasePart hoặc Attachment, đi theo vật. Âm một lần tự dọn khi phát xong;
-- âm lặp thì gọi handle:Stop(). Vật bị xóa thì âm mất theo.
function Audio.Attach(id: string, parent: Instance): Handle?
	if not (parent:IsA("BasePart") or parent:IsA("Attachment")) then
		warnOnce(`attach:{id}`, `[Audio] Attach("{id}") cần BasePart hoặc Attachment, nhận {parent.ClassName}`)
		return nil
	end
	local def, asset = resolve(id)
	if def == nil or asset == nil then
		return nil
	end
	return attachTo(id, def, asset, parent)
end

-- Âm 3D tại một điểm cố định (Attachment tạm trong Terrain, dọn cùng âm)
function Audio.PlayAt(id: string, position: Vector3): Handle?
	local def, asset = resolve(id)
	if def == nil or asset == nil then
		return nil
	end
	local anchor = Instance.new("Attachment")
	anchor.Name = `AudioAt_{id}`
	anchor.Parent = workspace.Terrain
	anchor.WorldPosition = position
	return attachTo(id, def, asset, anchor, anchor)
end

function Audio.SetGroupVolume(group: string, volume: number)
	groupVolume[group] = math.max(volume, 0)
	for entry in live do
		entry.player.Volume = volumeOf(entry)
	end
end

function Audio.GetGroupVolume(group: string): number
	return groupVolume[group] or 1
end

-- Quái

local function unbindMonster(model: Model)
	local pending = pendingKind[model]
	if pending then
		pendingKind[model] = nil
		pending:Disconnect()
	end
	local trove = monsterTroves[model]
	if trove then
		monsterTroves[model] = nil
		trove:Clean()
	end
end

local function bindMonster(model: Model, kind: string)
	local spec = AudioDefs.Monsters[kind]
	if spec == nil or monsterTroves[model] then
		return -- loại quái chưa có âm, hoặc đã gắn rồi
	end
	local trove = Trove.new()
	monsterTroves[model] = trove
	local loops = spec.Loop
	local enters = spec.Enter
	local root: BasePart? = nil
	local loop: Handle? = nil
	local loopId: string? = nil
	local alertToken = 0

	-- Âm lặp theo AIState hiện tại; chưa có HumanoidRootPart (streaming) thì tắt.
	-- Chase mà quái đang sững (Attribute AlertUntil, giờ server): chưa phát âm đuổi, hết sững mới phát.
	local function refresh(fade: number?)
		local state = model:GetAttribute("AIState")
		local id: string? = nil
		if root and loops and typeof(state) == "string" then
			id = loops[state]
			-- (Thành 17/12) LoopAfterTasks: chưa xong đủ task của đêm thì chưa phát âm lặp này (tiếng gừ lúc dí)
			local need = spec.LoopAfterTasks and spec.LoopAfterTasks[state]
			if need then
				local nightState = ReplicatedStorage:FindFirstChild("NightState")
				local done = if nightState then nightState:GetAttribute("TasksDone") else nil
				if typeof(done) ~= "number" or done < need then
					id = nil
				end
			end
			local alertUntil = model:GetAttribute("AlertUntil")
			local waitFor = if state == "Chase" and typeof(alertUntil) == "number"
				then alertUntil - workspace:GetServerTimeNow()
				else 0
			if waitFor > 0 then
				id = nil
				alertToken += 1
				local token = alertToken
				task.delay(waitFor, function()
					if token == alertToken and monsterTroves[model] == trove then
						refresh()
					end
				end)
			end
		end
		if id == loopId then
			return
		end
		if loop then
			loop:Stop(fade)
		end
		loopId = id
		loop = if id and root then Audio.Attach(id, root) else nil
	end

	-- HumanoidRootPart tới hoặc bị streaming gỡ: emitter cũ nằm trong root cũ, gắn lại từ đầu
	local function setRoot(newRoot: BasePart?)
		if loop then
			loop:Stop()
			loop = nil
		end
		loopId = nil
		root = newRoot
		refresh()
	end

	local current = model:FindFirstChild("HumanoidRootPart")
	if current and current:IsA("BasePart") then
		root = current
	end
	trove:Connect(model.ChildAdded, function(child: Instance)
		if child.Name == "HumanoidRootPart" and child:IsA("BasePart") then
			setRoot(child)
		end
	end)
	trove:Connect(model.ChildRemoved, function(child: Instance)
		if child == root then
			setRoot(nil)
		end
	end)
	trove:Connect(model:GetAttributeChangedSignal("AlertUntil"), function()
		refresh()
	end)
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	if spec.LoopAfterTasks and nightState then
		trove:Connect(nightState:GetAttributeChangedSignal("TasksDone"), function()
			refresh() -- vừa xong đủ task giữa lúc đang dí: bật tiếng ngay
		end)
	end
	trove:Connect(model:GetAttributeChangedSignal("AIState"), function()
		local state = model:GetAttribute("AIState")
		local enter: string? = nil
		if enters and typeof(state) == "string" then
			enter = enters[state]
		end
		if enter and root then
			Audio.Attach(enter, root)
		end
		refresh(FADE_SECONDS)
	end)
	trove:Add(function()
		if loop then
			loop:Stop()
			loop = nil
		end
	end)
	refresh()
end

-- Server đặt Parent vào Workspace trước rồi mới ghi Kind, nên Kind có thể tới sau
local function onWorkspaceChild(child: Instance)
	if not child:IsA("Model") then
		return
	end
	local model = child :: Model
	local kind = model:GetAttribute("Kind")
	if typeof(kind) == "string" then
		bindMonster(model, kind)
		return
	end
	if pendingKind[model] then
		return
	end
	pendingKind[model] = model:GetAttributeChangedSignal("Kind"):Connect(function()
		local newKind = model:GetAttribute("Kind")
		if typeof(newKind) == "string" then
			local pending = pendingKind[model]
			pendingKind[model] = nil
			if pending then
				pending:Disconnect()
			end
			bindMonster(model, newKind)
		end
	end)
end

local function onWorkspaceChildRemoved(child: Instance)
	if child:IsA("Model") then
		unbindMonster(child :: Model)
	end
end

local playStinger: (string) -> () -- khai báo trước, gán ở phần stinger dựng sẵn

-- Mình vừa bị dí (ChasedBy từ "" sang mã quái): phát stinger của loại quái đó
local function watchChase()
	local last = player:GetAttribute("ChasedBy")
	player:GetAttributeChangedSignal("ChasedBy"):Connect(function()
		local now = player:GetAttribute("ChasedBy")
		local wasChased = typeof(last) == "string" and last ~= ""
		last = now
		if wasChased or typeof(now) ~= "string" or now == "" then
			return
		end
		local spec = AudioDefs.Monsters[now]
		local stinger = spec and spec.ChaseStinger
		if stinger then
			playStinger(stinger)
		end
	end)
end

-- Stinger dựng sẵn (Thành 02/12): AudioPlayer tạo mới phải tải file (~0,5 giây) nên kêu trễ sau lúc quái phát
-- hiện. Mỗi stinger giữ một AudioPlayer đã nối loa và đã tải xong; bị dí thì tua về 0 và phát ngay.
local warmStingers: { [string]: AudioPlayer } = {}
local started = false
local pendingWarm: { string } = {} -- WarmStinger gọi trước Start: chờ có loa rồi mới dựng

local function warmStinger(id: string)
	if warmStingers[id] then
		return
	end
	local def, asset = resolve(id)
	if def == nil or asset == nil then
		return
	end
	local entry = newEntry(def, asset, SoundService)
	entry.player.Name = `Stinger_{id}`
	connect(entry.player, getOutput())
	warmStingers[id] = entry.player
end

local function preloadStingers()
	for _, spec in AudioDefs.Monsters do
		if spec.ChaseStinger then
			warmStinger(spec.ChaseStinger)
		end
	end
end

playStinger = function(id: string)
	local warm = warmStingers[id]
	if warm and warm.Parent and warm.IsReady then
		warm.TimePosition = 0
		warm:Play()
		return
	end
	Audio.Play2D(id) -- chưa tải xong: phát như cũ (trễ một chút)
end

-- Giữ một AudioPlayer cho mỗi file khác nhau: file đã nằm trong máy thì lần phát thật chạy ngay
local preloaded: { [string]: AudioPlayer } = {}

function Audio.Preload(ids: { string })
	for _, id in ids do
		local def = AudioDefs.Sounds[id]
		local asset = if def and typeof(def.Asset) == "string" then def.Asset :: string else ""
		if asset ~= "" and preloaded[asset] == nil then
			local audioPlayer = Instance.new("AudioPlayer")
			audioPlayer.Name = `Preload_{id}`
			audioPlayer.Asset = asset
			audioPlayer.Parent = SoundService
			preloaded[asset] = audioPlayer
		end
	end
end

function Audio.WarmStinger(id: string)
	if started then
		warmStinger(id)
	else
		table.insert(pendingWarm, id)
	end
end

function Audio.PlayStinger(id: string)
	playStinger(id)
end

-- Mã âm mà Monsters dùng phải có trong Sounds (gõ sai tên thì báo ngay lúc vào game)
local function checkDefs()
	local function check(kind: string, id: string)
		if AudioDefs.Sounds[id] == nil then
			warn(`[Audio] AudioDefs.Monsters.{kind} dùng "{id}" nhưng Sounds không có id này`)
		end
	end
	for kind, spec in AudioDefs.Monsters do
		local loops = spec.Loop
		if loops then
			for _, id in loops do
				check(kind, id)
			end
		end
		local enters = spec.Enter
		if enters then
			for _, id in enters do
				check(kind, id)
			end
		end
		local stinger = spec.ChaseStinger
		if stinger then
			check(kind, stinger)
		end
	end
end

function Audio.Start()
	checkDefs()
	for _, child in workspace:GetChildren() do
		onWorkspaceChild(child)
	end
	workspace.ChildAdded:Connect(onWorkspaceChild)
	workspace.ChildRemoved:Connect(onWorkspaceChildRemoved)
	watchChase()
	local output = SoundService:WaitForChild("AudioDeviceOutput", OUTPUT_WAIT)
	if output and output:IsA("AudioDeviceOutput") then
		deviceOutput = output
	end
	preloadStingers()
	started = true
	for _, id in pendingWarm do
		warmStinger(id)
	end
	table.clear(pendingWarm)
end

return Audio