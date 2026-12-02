-- HoatAnhNguoiChoi (ModuleScript, đặt trong ReplicatedStorage)
-- Ca Trực Cuối · v1.3 · bảng id + hàm phát anim của người chơi.
--
--   local HA = require(ReplicatedStorage.HoatAnhNguoiChoi)
--   HA.Phat(humanoid, "NamBo")                 -- phát, trả về AnimationTrack
--   HA.Dung(humanoid, "NamBo")                 -- dừng
--   HA.Phat(humanoid, "BiTom").Stopped:Wait()  -- anim một lần, chờ xong
--
-- Cứu đồng đội (GDD 4.8). Người cứu và người nằm mỗi người phát anim của mình:
--   đang giữ E 3 giây:   người cứu "CuuDongDoi"   · người nằm "DuocCuu"
--   giữ đủ 3 giây:       người cứu "CuuKeoDay"    · người nằm "DuocCuuDay"
--   dùng băng gạc:       người cứu "BangGac"      · người nằm "DuocCuuDay"
--   tự dậy sau 30 giây:  người nằm "DungDay"
-- Anim của người khác có thể phát từ server (Animator trên server cũng replicate),
-- hoặc gửi RemoteEvent để client của người đó tự phát.
--
-- Sau khi Publish trong Animation Editor, dán id vào bảng Id bên dưới.

local HA = {}

HA.Id = {
	-- Thân trên (chồng lên Dung / Di / Chay / DiCham của v1.1)
	CamDenPin   = 122987494970532, BamDen    = 122237611980287, GiuE      = 102794637714415, VanVan   = 85965919289915, Lau      = 135975540938541,
	ChotCua     = 125797501685921, KhiengThung = 125463193814490, UongNuoc = 132440296722716, UongCaPhe = 77837247639864, NemDo    = 130202439713604, ChiTay = 99763294609532,
	-- Toàn thân
	KeoCan      = 108230496651428, CuiXuong  = 109562648748781, ThoDoc    = 111648026528655, GiuCua   = 79338251118401, ChenDo   = 119982741677527,
	TrongTu     = 95297725972940, BiDayRaTu = 140415371337897, DungNghiem = 94141479368409,
	-- Bị bắt, nằm bò
	BiTom       = 136194053632562, NamBo     = 77896455264092, BoTruon   = 128498939469006, DungDay  = 71247978587749, NgaEvent = 92904217208032,
	-- Cứu và được cứu
	CuuDongDoi  = 116247623745842, CuuKeoDay = 127217628625473, BangGac   = 137257363022892, DuocCuu  = 103560126983874, DuocCuuDay = 114116976094778,
}

-- Nhóm loại trừ nhau: phát một anim trong nhóm thì dừng các anim khác cùng nhóm
HA.Nhom = {
	NamBo = { "NamBo", "BoTruon", "BiTom", "DungDay", "NgaEvent", "DuocCuu", "DuocCuuDay" },
	LamViec = { "GiuE", "VanVan", "Lau", "KeoCan", "CuiXuong", "CuuDongDoi", "CuuKeoDay", "BangGac",
		"ChotCua", "ChenDo", "GiuCua", "UongCaPhe" },
	CamDo = { "CamDenPin", "KhiengThung" },
}

local FADE = 0.15
local cache = setmetatable({}, { __mode = "k" })

local function layAnimator(humanoid)
	local a = humanoid:FindFirstChildOfClass("Animator")
	if not a then
		a = Instance.new("Animator")
		a.Parent = humanoid
	end
	return a
end

local function layTrack(humanoid, ten)
	local id = HA.Id[ten]
	if not id or id == 0 then
		warn("[HoatAnhNguoiChoi] Chưa có id cho anim:", ten)
		return nil
	end
	local animator = layAnimator(humanoid)
	local bang = cache[animator]
	if not bang then
		bang = {}
		cache[animator] = bang
	end
	local tr = bang[ten]
	if not tr then
		local anim = Instance.new("Animation")
		anim.Name = ten
		anim.AnimationId = "rbxassetid://" .. tostring(id)
		tr = animator:LoadAnimation(anim)
		bang[ten] = tr
	end
	return tr
end

local function timNhom(ten)
	for tenNhom, ds in pairs(HA.Nhom) do
		if table.find(ds, ten) then return tenNhom end
	end
	return nil
end

function HA.Dung(humanoid, ten, fade)
	local tr = layTrack(humanoid, ten)
	if tr and tr.IsPlaying then tr:Stop(fade or FADE) end
end

function HA.DungNhom(humanoid, tenNhom, triTru, fade)
	for _, t in ipairs(HA.Nhom[tenNhom] or {}) do
		if t ~= triTru and HA.Id[t] ~= 0 then HA.Dung(humanoid, t, fade) end
	end
end

function HA.Phat(humanoid, ten, fade, tocDo)
	local tr = layTrack(humanoid, ten)
	if not tr then return nil end
	local nhom = timNhom(ten)
	if nhom then HA.DungNhom(humanoid, nhom, ten, fade) end
	if not tr.IsPlaying then tr:Play(fade or FADE) end
	if tocDo then tr:AdjustSpeed(tocDo) end
	return tr
end

-- Nằm bò: tự đổi NamBo <-> BoTruon theo vận tốc, chỉnh tốc anim theo 7 stud/giây (GDD 4.8)
-- Gọi một lần khi bị bắt; trả về hàm huỷ (gọi khi bắt đầu được cứu hoặc tự đứng dậy).
function HA.BatDauNamBo(humanoid)
	local RunService = game:GetService("RunService")
	local root = humanoid.Parent and humanoid.Parent:FindFirstChild("HumanoidRootPart")
	local bo = HA.Phat(humanoid, "NamBo")
	local dangBo = false
	local ketNoi = RunService.Heartbeat:Connect(function()
		if not root then return end
		local v = root.AssemblyLinearVelocity
		local toc = Vector3.new(v.X, 0, v.Z).Magnitude
		if toc > 1 and not dangBo then
			dangBo = true
			bo = HA.Phat(humanoid, "BoTruon", 0.2)
		elseif toc <= 1 and dangBo then
			dangBo = false
			bo = HA.Phat(humanoid, "NamBo", 0.25)
		end
		if dangBo and bo then
			bo:AdjustSpeed(math.clamp(toc / 7, 0.4, 1.4))
		end
	end)
	return function()
		ketNoi:Disconnect()
	end
end

return HA
