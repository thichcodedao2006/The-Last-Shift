--!strict
-- Tools/BuildCryGirl: dựng model bé gái khóc vào ReplicatedStorage/ScareModels/CryGirl (thay bản cũ nếu có).
-- Chạy trong Command Bar của Studio (chế độ Edit), chạy lại khi đổi tạo hình hoặc tư thế; Ctrl+Z để hoàn tác:
--      require(game.ServerScriptService.Tools.BuildCryGirl)()
-- Mỗi part mang Attribute Joint (khớp nó bám) và Offset (CFrame so với khớp). Tóc bám khớp Head, có Offset riêng cho
-- từng tư thế (OffsetCry, OffsetQuiet, OffsetLunge) nên client chuyển dáng được mà tóc vẫn rủ đúng.
-- Part chỉ hiện ở một số dáng có Attribute Show (CryGirlDefs.Shows): đùi áo, chân váy, lớp tóc phủ mặt, hai khuôn mặt.
-- Mặt ghép bằng part (không dùng ảnh), nên không cần cấp quyền asset cho game.
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CryGirlDefs = require(ReplicatedStorage.Shared.Defs.CryGirlDefs)
local CryGirlRig = require(ReplicatedStorage.Shared.Util.CryGirlRig)

local DRESS = Color3.fromHex("#5a0d0e")
local TRIM = Color3.fromHex("#240606")
local SHOE = Color3.fromHex("#160c0b")
local HAIR = Color3.fromHex("#0b0708")
local STRANDS = { HAIR, Color3.fromHex("#141011"), Color3.fromHex("#1b1516") } -- lọn đậm nhạt xen kẽ cho rõ sợi
local SKIN = Color3.fromHex("#8f918b")
local BRUISE = Color3.fromHex("#45433f")
local ROT = Color3.fromHex("#231819")
local CRACK = Color3.fromHex("#1c1414")
local VOID = Color3.new(0, 0, 0)
local LIP = Color3.fromHex("#2c0d11")
local TOOTH = { Color3.fromHex("#8f8870"), Color3.fromHex("#7c765f"), Color3.fromHex("#9c9781") }

-- Đầu là khối cầu dẹt; mọi nét mặt đặt trên mặt cầu này
local SKULL = Vector3.new(0.94, 1.1, 0.9)
local SKULL_AT = Vector3.new(0, 0.48, 0.02)

local CURVE = 9 -- số điểm trên một lọn tóc
local OVER = 5 -- bao nhiêu điểm đầu nằm vòng trên đầu, còn lại buông xuống
local FLOOR = 0.03

type Lock = { kind: string, a: Vector3, b: Vector3, c: Vector3, len: number, w: number, jx: number, jz: number, ph: number }

local function buildLocks(): { Lock }
	local random = Random.new(7)
	local function rnd(): number
		return random:NextNumber()
	end
	local locks: { Lock } = {}
	local function add(kind: string, a: Vector3, b: Vector3, c: Vector3, len: number, w: number)
		table.insert(locks, { kind = kind, a = a, b = b, c = c, len = len, w = w, jx = (rnd() - 0.5) * 0.16, jz = (rnd() - 0.5) * 0.12, ph = rnd() * 6 })
	end
	for i = 0, 15 do
		local x = -0.5 + i / 15
		add("back", Vector3.new(x * 0.3, 1.08, -0.18), Vector3.new(x * 0.85, 0.98 - 0.5 * x * x, -0.46), Vector3.new(x * 1.04, 0.6, -0.58 - 0.03 * rnd()), 1.75 + rnd() * 0.5, 0.1)
	end
	for _, s in { -1, 1 } do
		for i = 0, 11 do
			local z = -0.5 + i * 0.084
			local c = z * z * 4
			add("side", Vector3.new(s * 0.03, 1.11 - 0.28 * c, z * 0.8), Vector3.new(s * (0.4 - 0.06 * c), 1.01 - 0.22 * c, z * 0.95), Vector3.new(s * (0.54 + 0.03 * rnd() - 0.07 * c), 0.66 - 0.1 * c + 0.08 * rnd(), z), 1.6 + rnd() * 0.6, 0.09)
		end
		-- veil: lớp tóc trước chỉ phủ xuống lúc gục đầu
		for i = 0, 7 do
			local q = i / 7
			add("veil", Vector3.new(s * 0.01, 1.1, 0.24 - 0.1 * rnd()), Vector3.new(s * (0.04 + 0.4 * q), 1.02, 0.43), Vector3.new(s * (0.03 + 0.46 * q), 0.74 + 0.1 * rnd(), 0.56 - 0.1 * q), 1.5 + rnd() * 0.7, 0.075)
		end
		for i = 0, 8 do
			local q = i / 8
			add("front", Vector3.new(s * 0.02, 1.11, 0.2), Vector3.new(s * (0.2 + 0.2 * q), 1, 0.42 - 0.06 * q), Vector3.new(s * (0.33 + 0.2 * q), 0.7, 0.52 - 0.1 * q + 0.03 * rnd()), 1.45 + rnd() * 0.6, 0.03 + 0.035 * q)
		end
		for i = 0, 2 do -- vài sợi mảnh vắt qua mặt
			add("front", Vector3.new(s * 0.02, 1.1, 0.24), Vector3.new(s * (0.1 + 0.03 * i), 0.97, 0.45), Vector3.new(s * (0.13 + 0.06 * i), 0.7, 0.54), 0.75 + rnd() * 0.7, 0.012)
		end
	end
	return locks
end

-- Các điểm dọc một lọn tóc ở một tư thế, trong hệ của bé
local function comb(lock: Lock, head: CFrame, torso: CFrame, sweep: number, bow: number): { Vector3 }
	local function spread(p: Vector3): Vector3
		if lock.kind ~= "front" then
			return p
		end
		return Vector3.new(p.X * (1 - 0.35 * bow) * (1 + 0.6 * math.min(1, sweep)), p.Y, p.Z)
	end
	local a, b, c = spread(lock.a), spread(lock.b), spread(lock.c)
	local over1 = a:Lerp(b, 0.5) + Vector3.new(0, 0.035, 0)
	local over3 = b:Lerp(c, 0.5)
	local points = { a, over1, b, Vector3.new(over3.X * 1.06, over3.Y, over3.Z), c }
	for i, p in points do
		points[i] = head * p
	end
	local dir = if lock.kind == "back" then torso:VectorToWorldSpace(Vector3.new(0, -1, -0.02)) else Vector3.new(0, -1, 0)
	dir = (dir + Vector3.new(lock.jx, 0, lock.jz - sweep * (if lock.kind == "front" then 0.25 else 0.9))).Unit
	local step = lock.len / (CURVE - OVER)
	for i = OVER + 1, CURVE do
		local q = (i - OVER) / (CURVE - OVER)
		local p = points[i - 1] + dir * step
		p += Vector3.new(math.sin(q * 5 + lock.ph) * 0.03, 0, 0)
		if p.Y < FLOOR then -- chạm sàn thì xoè ra
			local under = FLOOR - p.Y
			p = Vector3.new(p.X + lock.jx * under, 0.025 + 0.02 * q, p.Z + (if lock.kind == "back" then -1 else 1) * under * 0.25)
		end
		table.insert(points, p)
	end
	return points
end

-- CFrame của khúc tóc nối hai điểm: trục Y dọc khúc, mặt bẹt quay ra ngoài đầu
local function strand(from: Vector3, to: Vector3, center: Vector3): CFrame
	local up = (to - from).Unit
	local middle = (from + to) / 2
	local out = middle - center
	out -= up * out:Dot(up)
	if out.Magnitude < 0.01 then
		out = Vector3.zAxis - up * up.Z
	end
	local back = out.Unit
	return CFrame.fromMatrix(middle, up:Cross(back), up, back)
end

-- Khung đặt một nét lên mặt cầu tại (x, y) tính từ tâm mặt: Z hướng ra ngoài da, Y hướng lên
local function onSkull(x: number, y: number, lift: number?): CFrame
	local half = SKULL / 2
	local z = half.Z * math.sqrt(math.max(0.02, 1 - (x / half.X) ^ 2 - (y / half.Y) ^ 2))
	local normal = Vector3.new(x / half.X ^ 2, y / half.Y ^ 2, z / half.Z ^ 2).Unit
	local right = Vector3.yAxis:Cross(normal).Unit
	return CFrame.fromMatrix(SKULL_AT + Vector3.new(x, y, z) + normal * (lift or 0), right, normal:Cross(right), normal)
end

local function buildFace(part: (string, Vector3, Color3) -> Part, bind: (Part, string, CFrame, string?) -> (), mesh: (Part, Enum.MeshType) -> (), blotch: (string, CFrame, Vector3, Color3, string?) -> ())
	local random = Random.new(11)
	local head = part("Head", SKULL, SKIN)
	head.Material = Enum.Material.SmoothPlastic
	mesh(head, Enum.MeshType.Sphere)
	bind(head, "Head", CFrame.new(SKULL_AT))

	-- Nét mảnh nối hai điểm trên mặt
	local function stroke(ax: number, ay: number, bx: number, by: number, width: number, color: Color3, lift: number, show: string?)
		local a, b = onSkull(ax, ay, lift), onSkull(bx, by, lift)
		local middle = onSkull((ax + bx) / 2, (ay + by) / 2, lift)
		local p = part("Line", Vector3.new(width, (b.Position - a.Position).Magnitude + width * 0.5, 0.012), color)
		p.Material = if color == VOID then Enum.Material.Neon else Enum.Material.SmoothPlastic
		p.CastShadow = false
		local up = (b.Position - a.Position).Unit
		local right = up:Cross(middle.ZVector).Unit
		bind(p, "Head", CFrame.fromMatrix((a.Position + b.Position) / 2, right, up, right:Cross(up)), show)
	end
	local function crack(x: number, y: number, angle: number, count: number, width: number)
		for i = 1, count do
			local length = 0.035 + random:NextNumber() * 0.045
			local nx, ny = x + math.cos(angle) * length, y + math.sin(angle) * length
			stroke(x, y, nx, ny, width * (1.2 - i / count), CRACK, 0.002)
			x, y = nx, ny
			angle += (random:NextNumber() - 0.5) * 1.4
		end
	end

	-- Da hư: mảng thâm, bong tróc, vết nứt
	blotch("Head", onSkull(-0.26, -0.18), Vector3.new(0.2, 0.24, 0.016), BRUISE)
	blotch("Head", onSkull(0.27, -0.16), Vector3.new(0.18, 0.22, 0.016), BRUISE)
	blotch("Head", onSkull(0.02, 0.3), Vector3.new(0.16, 0.1, 0.014), Color3.fromHex("#7b7a78"))
	blotch("Head", onSkull(0.14, 0.26), Vector3.new(0.07, 0.05, 0.018), ROT)
	blotch("Head", onSkull(-0.08, -0.36), Vector3.new(0.08, 0.06, 0.018), ROT)
	crack(0.08, 0.4, -1.9, 5, 0.014)
	crack(-0.24, 0.3, -0.6, 5, 0.012)
	crack(0.36, 0.02, -2.4, 4, 0.012)
	crack(-0.34, -0.08, 0.5, 4, 0.01)

	-- Mũi
	for _, s in { -1, 1 } do
		blotch("Head", onSkull(s * 0.026, -0.13, 0.004), Vector3.new(0.034, 0.034, 0.02), VOID)
	end

	-- Hốc mắt rỗng, vệt đen chảy xuống má
	for _, wide in { false, true } do
		local show = if wide then "FaceWide" else "FaceShut"
		for _, s in { -1, 1 } do
			local w, h = if wide then 0.25 else 0.2, if wide then 0.23 else 0.15
			local eye = onSkull(s * 0.17, 0.05) * CFrame.Angles(0, 0, s * (if wide then 0.3 else -0.16))
			blotch("Head", eye, Vector3.new(w + 0.1, h + 0.1, 0.03), BRUISE, show)
			blotch("Head", eye, Vector3.new(w + 0.04, h + 0.04, 0.045), ROT, show)
			blotch("Head", eye, Vector3.new(w, h, 0.06), VOID, show)
			for i = 0, 2 do
				local x = s * 0.17 - 0.05 + i * 0.045
				local length = 0.1 + random:NextNumber() * (if wide then 0.2 else 0.16)
				stroke(x, 0, x + s * 0.01, -length * 0.55, 0.014, VOID, 0.004, show)
				stroke(x + s * 0.01, -length * 0.55, x + s * 0.006, -length, 0.009, VOID, 0.004, show)
			end
		end
	end

	-- Miệng khép: một vết rạch khâu
	for i = -2, 1 do
		stroke(i * 0.05, -0.3 + math.abs(i) * -0.004, (i + 1) * 0.05, -0.3 + math.abs(i + 1) * -0.004, 0.016, CRACK, 0.004, "FaceShut")
		stroke(i * 0.05 + 0.025, -0.275, i * 0.05 + 0.022, -0.33, 0.006, CRACK, 0.006, "FaceShut")
	end

	-- Miệng cười rách tới mang tai: các vạt đen, viền môi rách, hai hàm răng nhọn
	local columns = 22
	local function upper(t: number): number
		return -0.2 + math.abs(t) ^ 1.7 * 0.22
	end
	local function lower(t: number): number
		return -0.4 + math.abs(t) ^ 1.9 * 0.41
	end
	for i = 0, columns - 1 do
		local t0, t1 = i / columns * 2 - 1, (i + 1) / columns * 2 - 1
		local t = (t0 + t1) / 2
		local reach = 0.415
		local x = t * reach
		local top, bottom = upper(t), lower(t)
		for k = 0, 2 do -- vạt đen chia ba khúc để ôm theo mặt cầu
			local a = top + (bottom - top) * k / 3
			local b = top + (bottom - top) * (k + 1) / 3
			stroke(x, a, x, b, reach * 2 / columns / math.sqrt(math.max(0.2, 1 - (x / 0.47) ^ 2)) + 0.01, VOID, 0.004, "FaceWide")
		end
		stroke(t0 * reach, upper(t0), t1 * reach, upper(t1), 0.026, LIP, 0.01, "FaceWide")
		stroke(t0 * reach, lower(t0), t1 * reach, lower(t1), 0.026, LIP, 0.01, "FaceWide")
		local room = top - bottom
		if room > 0.035 then
			for _, up in { true, false } do
				local length = math.min(room * 0.95, 0.07 + random:NextNumber() * 0.06)
				local tooth = part("Tooth", Vector3.new(0.032, length, 0.028), TOOTH[random:NextInteger(1, #TOOTH)])
				tooth.Material = Enum.Material.SmoothPlastic
				tooth.CastShadow = false
				mesh(tooth, Enum.MeshType.Sphere)
				local y = if up then top - length * 0.36 else bottom + length * 0.36
				bind(tooth, "Head", onSkull(x + (if up then 0 else 0.012), y, 0.008) * CFrame.Angles(0, 0, (random:NextNumber() - 0.5) * 0.3), "FaceWide")
			end
		end
	end
end

local function build(): Model
	local model = Instance.new("Model")
	model.Name = CryGirlDefs.ModelName
	local rest = CryGirlRig.Joints(CryGirlDefs.Poses.Cry, CryGirlRig.Still)

	local function part(name: string, size: Vector3, color: Color3): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = color
		p.Material = Enum.Material.Fabric
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.Parent = model
		return p
	end
	local function mesh(p: Part, kind: Enum.MeshType)
		local m = Instance.new("SpecialMesh")
		m.MeshType = kind
		m.Parent = p
	end
	local function bind(p: Part, joint: string, offset: CFrame, show: string?)
		p:SetAttribute("Joint", joint)
		p:SetAttribute("Offset", offset)
		p:SetAttribute("Show", show)
		p.CFrame = rest[joint] * offset
	end
	local function blotch(joint: string, offset: CFrame, size: Vector3, color: Color3, show: string?)
		local p = part("Mark", size, color)
		p.Material = if color == VOID then Enum.Material.Neon else Enum.Material.SmoothPlastic -- Neon đen: đen đặc, không bắt sáng
		p.CastShadow = false
		mesh(p, Enum.MeshType.Sphere)
		bind(p, joint, offset, show)
	end

	local root = part("Root", Vector3.new(0.4, 0.4, 0.4), HAIR)
	root.Transparency = 1
	root.CastShadow = false
	root.CFrame = CFrame.Angles(0, math.pi, 0) -- mặt trước của Root (-Z) trùng phía trước của bé (+Z)
	model.PrimaryPart = root

	-- Thân
	local at = CFrame.new
	bind(part("Hips", Vector3.new(0.86, 0.42, 0.52), DRESS), "Hips", at(0, 0.05, 0))
	bind(part("Chest", Vector3.new(0.9, 1.12, 0.5), DRESS), "Torso", at(0, 0.56, 0))
	bind(part("Belt", Vector3.new(0.94, 0.12, 0.54), TRIM), "Torso", at(0, 0.3, 0))
	bind(part("Collar", Vector3.new(0.46, 0.1, 0.42), TRIM), "Torso", at(0, 1.13, 0.01))
	local neck = part("Neck", Vector3.new(0.26, 0.3, 0.26), SKIN)
	neck.Material = Enum.Material.SmoothPlastic
	bind(neck, "Torso", at(0, 1.2, 0))

	-- Chân váy lúc đứng: các vạt nghiêng xoè quanh hông
	local panels = 12
	for i = 0, panels - 1 do
		local yaw = i / panels * math.pi * 2
		local panel = part("Skirt", Vector3.new(0.4, 1.08, 0.05), DRESS)
		bind(panel, "Hips", CFrame.new(0, 0.1, 0) * CFrame.Angles(0.3, 0, 0) * CFrame.Angles(0, yaw, 0) * at(0, 0, 0.36) * CFrame.Angles(-0.28, 0, 0) * at(0, -0.54, 0), "Stand")
	end

	for _, s in { -1, 1 } do
		local tag = if s < 0 then "L" else "R"
		bind(part("UpperArm", Vector3.new(0.3, 0.76, 0.32), DRESS), "Arm" .. tag, at(0, -0.28, 0))
		bind(part("LowerArm", Vector3.new(0.27, 0.62, 0.29), DRESS), "Fore" .. tag, at(0, -0.22, 0))
		bind(part("Cuff", Vector3.new(0.3, 0.08, 0.32), TRIM), "Fore" .. tag, at(0, -0.52, 0))
		local palm = part("Hand", Vector3.new(0.2, 0.2, 0.13), SKIN)
		palm.Material = Enum.Material.SmoothPlastic
		bind(palm, "Fore" .. tag, at(0, -0.64, 0))
		for i = 0, 3 do
			local finger = part("Finger", Vector3.new(0.042, 0.24, 0.05), SKIN)
			finger.Material = Enum.Material.SmoothPlastic
			bind(finger, "Fore" .. tag, at(-0.075 + i * 0.05, -0.82, 0.02) * CFrame.Angles(-0.25, 0, 0))
		end
		bind(part("Thigh", Vector3.new(0.34, 0.86, 0.38), DRESS), "Leg" .. tag, at(0, -0.36, 0), "Stand")
		bind(part("Lap", Vector3.new(0.45, 0.9, 0.5), DRESS), "Leg" .. tag, at(0, -0.36, 0), "Sit")
		local shin = part("Shin", Vector3.new(0.28, 0.76, 0.3), SKIN)
		shin.Material = Enum.Material.SmoothPlastic
		bind(shin, "Shin" .. tag, at(0, -0.32, 0))
		blotch("Shin" .. tag, at(s * 0.04, -0.2, 0.15), Vector3.new(0.13, 0.2, 0.02), BRUISE)
		blotch("Shin" .. tag, at(-s * 0.06, -0.48, 0.15), Vector3.new(0.09, 0.12, 0.02), ROT)
		bind(part("Shoe", Vector3.new(0.3, 0.18, 0.5), SHOE), "Shin" .. tag, at(0, -0.68, 0.09))
	end

	buildFace(part, bind, mesh, blotch)
	local cap = part("HairCap", Vector3.new(1.06, 1, 0.94), HAIR)
	mesh(cap, Enum.MeshType.Sphere)
	bind(cap, "Head", at(0, 0.64, -0.13))

	-- Tóc: chải từng lọn ở cả ba tư thế rồi ghi lại vị trí so với đầu
	local combed: { [string]: { joints: { [string]: CFrame }, sweep: number, bow: number } } = {}
	for _, name in CryGirlDefs.PoseNames do
		combed[name] = {
			joints = CryGirlRig.Joints(CryGirlDefs.Poses[name], CryGirlRig.Still),
			sweep = CryGirlDefs.HairSweep[name],
			bow = CryGirlDefs.HairBow[name],
		}
	end
	for index, lock in buildLocks() do
		local curves: { [string]: { Vector3 } } = {}
		for name, c in combed do
			curves[name] = comb(lock, c.joints.Head, c.joints.Torso, c.sweep, c.bow)
		end
		for i = 1, CURVE - 1 do
			local q = (i - 1) / (CURVE - 1)
			local width = lock.w * 2 * (if i < OVER then 1 else 1 - 0.7 * ((q - 0.4) / 0.6) ^ 2)
			local length = 0 -- dài nhất trong các tư thế, để khúc nào cũng nối kín
			for _, curve in curves do
				length = math.max(length, (curve[i + 1] - curve[i]).Magnitude)
			end
			local hair = part("Hair", Vector3.new(width, length + 0.06, math.max(width * 0.5, 0.05)), STRANDS[index % #STRANDS + 1])
			hair.CastShadow = false
			bind(hair, "Head", CFrame.identity, if lock.kind == "veil" then "Veil" else nil)
			for name, c in combed do
				local curve = curves[name]
				local cframe = strand(curve[i], curve[i + 1], c.joints.Head * Vector3.new(0, 0.48, 0))
				hair:SetAttribute("Offset" .. name, c.joints.Head:ToObjectSpace(cframe))
			end
			local offset = hair:GetAttribute("OffsetCry") :: CFrame
			hair:SetAttribute("Offset", offset)
			hair.CFrame = rest.Head * offset
		end
	end

	-- Mặc định là dáng ngồi khóc
	for _, p in model:GetChildren() do
		local show = p:GetAttribute("Show")
		if p:IsA("BasePart") and show and not CryGirlDefs.Shows.Cry[show] then
			p.Transparency = 1
		end
	end
	return model
end

return function(): Model
	local folder = ReplicatedStorage:FindFirstChild("ScareModels")
	assert(folder, "[BuildCryGirl] Thiếu ReplicatedStorage/ScareModels")
	local model = build()
	local old = folder:FindFirstChild(CryGirlDefs.ModelName)
	if old then
		old:Destroy()
	end
	model.Parent = folder
	ChangeHistoryService:SetWaypoint("BuildCryGirl")
	print(`[BuildCryGirl] Xong: {#model:GetChildren()} part trong ReplicatedStorage/ScareModels/{model.Name}`)
	return model
end
