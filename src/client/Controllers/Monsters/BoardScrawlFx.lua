--!strict
-- Chữ "LIGHTS OFF" nguệch ngoạc trên bảng, phía client (K5, Sinh 25/12). Config.BoardScare.
-- Server BoardScareService đặt Part vô hình tag BoardScrawl áp mặt bảng; từ giờ server WriteAt, máy này viết chậm từng
-- nét lên SurfaceGui, mỗi nét kèm tiếng phấn rít 3D. Vào muộn thì thấy ngay phần đã viết, không nghe lại tiếng cũ.
-- Nét chữ là các vạch ngắn lệch ngẫu nhiên, tô Passes lượt; hạt giống lấy từ WriteAt nên mọi máy thấy giống nhau.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local BoardScrawlFx = {}

local TAG = "BoardScrawl"
local SCREECH_SOUND = "Bang_PhanRit"
local CHALK_SOUND = "Bang_PhanViet"
local PIXELS_PER_STUD = 60
local STEP = 0.035 -- độ dài mỗi vạch, theo chiều cao bảng chữ

-- Nét của từng chữ, toạ độ 0..1 trong ô chữ (x sang phải, y xuống dưới), theo thứ tự viết
type Stroke = { Vector2 }
local function v(x: number, y: number): Vector2
	return Vector2.new(x, y)
end
local GLYPHS: { [string]: { width: number, strokes: { Stroke } } } = {
	D = { width = 0.6, strokes = {
		{ v(0.12, 0.02), v(0.08, 0.5), v(0.14, 1) },
		{ v(0, 0.06), v(0.55, 0.12), v(0.95, 0.42), v(0.88, 0.72), v(0.5, 0.95), v(0.02, 0.98) },
	} },
	I = { width = 0.35, strokes = {
		{ v(0.5, 0), v(0.42, 0.55), v(0.55, 1.04) },
		{ v(0.05, 0.05), v(0.95, 0) },
		{ v(0.02, 1), v(1, 0.95) },
	} },
	E = { width = 0.5, strokes = {
		{ v(0.1, 0), v(0.16, 0.5), v(0.06, 1.02) },
		{ v(0.02, 0.06), v(1, 0) },
		{ v(0.1, 0.5), v(0.78, 0.44) },
		{ v(0, 0.98), v(1.05, 0.92) },
	} },
	["!"] = { width = 0.16, strokes = {
		{ v(0.65, -0.05), v(0.4, 0.7) },
		{ v(0.25, 0.92), v(0.6, 1) },
	} },
	L = { width = 0.48, strokes = {
		{ v(0.14, 0), v(0.08, 0.5), v(0.12, 0.98), v(1.02, 0.93) },
	} },
	G = { width = 0.62, strokes = {
		{ v(0.95, 0.14), v(0.55, 0), v(0.12, 0.3), v(0.08, 0.7), v(0.5, 1), v(0.92, 0.82), v(0.9, 0.54) },
		{ v(0.5, 0.56), v(1.05, 0.52) },
	} },
	H = { width = 0.58, strokes = {
		{ v(0.1, 0), v(0.06, 0.52), v(0.12, 1.02) },
		{ v(0.94, -0.02), v(0.88, 0.5), v(0.96, 1) },
		{ v(0.08, 0.52), v(0.92, 0.46) },
	} },
	T = { width = 0.56, strokes = {
		{ v(0, 0.08), v(1.02, 0) },
		{ v(0.52, 0.04), v(0.46, 0.55), v(0.54, 1.03) },
	} },
	S = { width = 0.52, strokes = {
		{ v(0.94, 0.12), v(0.5, -0.02), v(0.1, 0.2), v(0.28, 0.46), v(0.78, 0.58), v(0.94, 0.8), v(0.5, 1.02), v(0.02, 0.88) },
	} },
	O = { width = 0.62, strokes = {
		{ v(0.5, 0), v(0.1, 0.28), v(0.06, 0.7), v(0.48, 1.02), v(0.92, 0.74), v(0.94, 0.3), v(0.46, -0.03) },
	} },
	F = { width = 0.5, strokes = {
		{ v(0.12, 0), v(0.16, 0.5), v(0.08, 1.03) },
		{ v(0.02, 0.05), v(1.02, 0) },
		{ v(0.1, 0.5), v(0.8, 0.44) },
	} },
	[" "] = { width = 0.3, strokes = {} },
}

-- Một lần đặt phấn: các vạch hiện dần từ from tới to (giây, tính từ WriteAt)
type Pull = { frames: { Frame }, from: number, to: number }

local controllers: { [string]: any } = {}
local LETTER_GAP = 0.12 -- theo chiều cao chữ

local function line(parent: Instance, a: Vector2, b: Vector2, thickness: number): Frame
	local delta = b - a
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
	frame.Size = UDim2.fromOffset(delta.Magnitude + thickness * 0.6, thickness)
	frame.Rotation = math.deg(math.atan2(delta.Y, delta.X))
	frame.BackgroundColor3 = Config.BoardScare.Color
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = parent
	return frame
end

-- Dựng mọi vạch (ẩn), chia theo nét và xếp giờ viết
local function build(gui: SurfaceGui, canvas: Vector2, seed: number): { Pull }
	local c = Config.BoardScare
	local random = Random.new(seed)
	local letters = string.split(c.Text, "")
	local units = 0
	for _, letter in letters do
		local glyph = GLYPHS[letter]
		if glyph then
			units += glyph.width + LETTER_GAP
		end
	end
	-- Chừa lề cho nét lệch ra ngoài
	local height = math.min(canvas.Y * 0.8, canvas.X * 0.92 / math.max(units - LETTER_GAP, 0.1))
	local x = (canvas.X - (units - LETTER_GAP) * height) / 2
	local top = (canvas.Y - height) / 2
	local jitter = c.Jitter * height
	local function shake(amount: number): Vector2
		return Vector2.new(random:NextNumber(-amount, amount), random:NextNumber(-amount, amount))
	end

	local pulls: { Pull } = {}
	local clock = 0
	for _, letter in letters do
		local glyph = GLYPHS[letter]
		if glyph == nil then
			warn(`[BoardScrawlFx] Chưa có nét cho chữ "{letter}"`)
			continue
		end
		local origin = Vector2.new(x, top + random:NextNumber(-0.05, 0.05) * height)
		local tilt = math.rad(random:NextNumber(-c.LetterTilt, c.LetterTilt))
		local cos, sin = math.cos(tilt), math.sin(tilt)
		-- Điểm trong ô chữ → toạ độ trên bảng, xoay quanh tâm chữ
		local function place(p: Vector2): Vector2
			local dx, dy = (p.X - 0.5) * glyph.width * height, (p.Y - 0.5) * height
			return origin + Vector2.new(glyph.width * height / 2 + dx * cos - dy * sin, height / 2 + dx * sin + dy * cos)
		end
		for _, stroke in glyph.strokes do
			local frames: { Frame } = {}
			local length = 0
			local last: Vector2? = nil
			for pass = 1, c.Passes do
				-- Lượt chẵn kéo ngược lại, như cào qua cào lại không nhấc phấn
				local points = table.clone(stroke)
				if pass % 2 == 0 then
					for i = 1, #stroke do
						points[i] = stroke[#stroke + 1 - i]
					end
				end
				local drift = shake(c.PassDrift * height)
				for i = 2, #points do
					local from = place(points[i - 1]) + drift
					local to = place(points[i]) + drift
					length += (to - from).Magnitude / height
					local count = math.max(1, math.ceil((to - from).Magnitude / (STEP * height)))
					for k = 1, count do
						local point = from:Lerp(to, k / count) + shake(jitter)
						local thickness = c.Thickness * height * random:NextNumber(0.55, 1.25)
						table.insert(frames, line(gui, last or from, point, thickness))
						last = point
					end
				end
			end
			local seconds = math.max(length / c.StrokeSpeed, c.StrokeMinSeconds)
			table.insert(pulls, { frames = frames, from = clock, to = clock + seconds })
			clock += seconds + c.StrokePause
		end
		clock += c.LetterPause
		x += (glyph.width + LETTER_GAP) * height
	end
	return pulls
end

-- Âm của một bảng, nạp sẵn và để im: Attach lúc đặt phấn thì trễ gần nửa giây, nét ngắn sẽ câm
local function loadVoices(anchor: BasePart): { any }
	local voices: { any } = {}
	local audio: any = controllers.Audio
	if audio == nil then
		return voices
	end
	local function add(id: string)
		local voice = audio.Attach(id, anchor)
		if voice then
			voice:SetVolume(0)
			table.insert(voices, voice)
		end
	end
	add(CHALK_SOUND) -- luôn đứng đầu
	for _ = 1, Config.BoardScare.ScreechVoices do
		add(SCREECH_SOUND)
	end
	return voices
end

-- owner[voice]: nét đang dùng tiếng đó; nét sau đã dùng lại thì thôi không tắt nữa
local function fadeOut(voice: any, owner: { [any]: number }, index: number)
	local steps = 4
	for i = steps - 1, 0, -1 do
		if owner[voice] ~= index then
			return
		end
		voice:SetVolume(i / steps)
		task.wait(Config.BoardScare.SoundFade / steps)
	end
end

local function draw(anchor: Instance)
	local writeAt = anchor:GetAttribute("WriteAt")
	if not anchor:IsA("BasePart") or type(writeAt) ~= "number" then
		return
	end
	local c = Config.BoardScare
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Scrawl"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = PIXELS_PER_STUD
	gui.LightInfluence = c.LightInfluence
	gui.ResetOnSpawn = false
	local canvas = Vector2.new(anchor.Size.X, anchor.Size.Y) * PIXELS_PER_STUD
	local pulls = build(gui, canvas, math.floor(writeAt * 1000) % 2 ^ 31)
	gui.Parent = anchor

	task.spawn(function()
		local voices = if writeAt + (if #pulls > 0 then pulls[#pulls].to else 0) > workspace:GetServerTimeNow()
			then loadVoices(anchor)
			else {}
		local owner: { [any]: number } = {}
		for index, pull in pulls do
			local wait = writeAt + pull.from - workspace:GetServerTimeNow()
			if wait > 0 then
				task.wait(wait)
			end
			-- Tiếng của nét: phấn cạ và một tiếng rít; nét đã viết xong trước khi vào thì im
			local playing: { any } = {}
			if workspace:GetServerTimeNow() < writeAt + pull.to then
				if voices[1] then
					voices[1]:Seek(0)
					table.insert(playing, voices[1])
				end
				if #voices > 1 then
					local screech = voices[2 + index % (#voices - 1)]
					screech:Seek(c.ScreechStart)
					table.insert(playing, screech)
				end
				for _, voice in playing do
					owner[voice] = index
					voice:SetVolume(1)
				end
			end
			local shown = 0
			while shown < #pull.frames do
				if anchor.Parent == nil then
					return -- âm gắn trên anchor nên mất theo
				end
				local elapsed = workspace:GetServerTimeNow() - writeAt - pull.from
				local target = math.clamp(math.ceil(elapsed / (pull.to - pull.from) * #pull.frames), 0, #pull.frames)
				while shown < target do
					shown += 1
					pull.frames[shown].Visible = true
				end
				if shown < #pull.frames then
					task.wait()
				end
			end
			for _, voice in playing do
				task.spawn(fadeOut, voice, owner, index)
			end
		end
		task.wait(c.SoundFade * 2)
		for _, voice in voices do
			voice:Stop()
		end
	end)
end

function BoardScrawlFx.Init(c: { [string]: any })
	controllers = c
end

function BoardScrawlFx.Start()
	CollectionService:GetInstanceAddedSignal(TAG):Connect(draw)
	for _, anchor in CollectionService:GetTagged(TAG) do
		draw(anchor)
	end
end

return BoardScrawlFx
