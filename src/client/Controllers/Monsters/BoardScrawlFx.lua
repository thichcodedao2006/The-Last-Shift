--!strict
-- Chữ "DIE !!!" nguệch ngoạc trên bảng, phía client (K5, Sinh 25/12). Config.BoardScare.
-- Server BoardScareService đặt Part vô hình tag BoardScrawl áp mặt bảng; từ giờ server WriteAt, máy này vẽ dần từng
-- nét lên SurfaceGui trong WriteSeconds giây. Vào muộn thì thấy ngay phần đã viết.
-- Nét chữ là các vạch ngắn lệch ngẫu nhiên, tô Passes lượt; hạt giống lấy từ WriteAt nên mọi máy thấy giống nhau.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local BoardScrawlFx = {}

local TAG = "BoardScrawl"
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
	[" "] = { width = 0.12, strokes = {} },
}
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

-- Dựng mọi vạch (ẩn), trả về theo thứ tự viết
local function build(gui: SurfaceGui, canvas: Vector2, seed: number): { Frame }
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

	local frames: { Frame } = {}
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
			for _ = 1, c.Passes do
				local drift = shake(c.PassDrift * height)
				local last = place(stroke[1]) + drift
				for i = 2, #stroke do
					local from = place(stroke[i - 1]) + drift
					local to = place(stroke[i]) + drift
					local count = math.max(1, math.ceil((to - from).Magnitude / (STEP * height)))
					for k = 1, count do
						local point = from:Lerp(to, k / count) + shake(jitter)
						local thickness = c.Thickness * height * random:NextNumber(0.55, 1.25)
						table.insert(frames, line(gui, last, point, thickness))
						last = point
					end
				end
			end
		end
		x += (glyph.width + LETTER_GAP) * height
	end
	return frames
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
	local frames = build(gui, canvas, math.floor(writeAt * 1000) % 2 ^ 31)
	gui.Parent = anchor

	task.spawn(function()
		local shown = 0
		while shown < #frames and anchor.Parent ~= nil do
			local elapsed = workspace:GetServerTimeNow() - writeAt
			local target = math.clamp(math.floor(elapsed / c.WriteSeconds * #frames), 0, #frames)
			while shown < target do
				shown += 1
				frames[shown].Visible = true
			end
			task.wait()
		end
	end)
end

function BoardScrawlFx.Init(_controllers: { [string]: any }) end

function BoardScrawlFx.Start()
	CollectionService:GetInstanceAddedSignal(TAG):Connect(draw)
	for _, anchor in CollectionService:GetTagged(TAG) do
		draw(anchor)
	end
end

return BoardScrawlFx
