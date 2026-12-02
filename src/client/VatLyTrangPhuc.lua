-- VatLyTrangPhuc (LocalScript, đặt trong StarterPlayer > StarterPlayerScripts)
-- Ca Trực Cuối · v1.3 · vật lý phụ kiện nhẹ (chỉ hình ảnh, chạy ở client).
--
-- Không dùng physics constraint (dễ giật, tốn trên mobile). Mỗi món treo là một con lắc
-- lò xo tắt dần 2 trục quanh bản lề ở mép trên:
--   lực = trọng lực - cản gió * vận tốc - quán tính * gia tốc   (tính tại bản lề)
--   góc đích = hướng của lực trong khung bản lề, kẹp theo giới hạn từng món
--   góc thật đuổi theo góc đích bằng lò xo (DoCung, Giam)
-- Vận tốc lấy từ vị trí bản lề qua từng khung hình, nên nhịp nhún của anim, lúc xoay người,
-- dừng gấp hay ngã xuống nằm bò đều tự làm món đồ phản ứng.
--
-- Nguồn khớp:
--  1. Weld có tag "VatLyVai" (do MacDongPhuc tạo).
--  2. Bone tên bắt đầu bằng "Vat_" trong mesh skinned (khi có model Blender thật).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local CH = require(ReplicatedStorage:WaitForChild("CauHinhDongPhuc"))

local TAM_XA = 90        -- chỉ mô phỏng món đồ trong 90 stud quanh camera
local BUOC = 1 / 60      -- bước tích phân
local MAX_BUOC = 4
local GIA_TOC_TOI_DA = 400
local VAN_TOC_DICH_CHUYEN = 150 -- nhanh hơn mức này coi là teleport / respawn, bỏ khung

local danhSach = {}

local function so(obj, ten, macDinh, du)
	local v = obj:GetAttribute(ten)
	if typeof(v) == "number" then return v end
	if macDinh and typeof(macDinh[ten]) == "number" then return macDinh[ten] end
	return du
end

local function dangKy(khop)
	if danhSach[khop] then return end
	local laBone = khop:IsA("Bone")
	local md = laBone and CH.VatLy.MacDinhBone or nil
	local goc
	if laBone then
		goc = khop.CFrame
	else
		goc = khop.C0
	end
	danhSach[khop] = {
		khop = khop,
		laBone = laBone,
		goc = goc,
		theta = 0, phi = 0, vTheta = 0, vPhi = 0,
		pTruoc = nil, vTruoc = Vector3.zero, vMuot = Vector3.zero, aMuot = Vector3.zero,
		k = so(khop, "DoCung", md, 120),
		c = so(khop, "Giam", md, 12),
		keo = so(khop, "CanGio", md, 0.02),
		quanTinh = so(khop, "QuanTinh", md, 0.02),
		trongLuc = so(khop, "TrongLuc", md, 1),
		truoc = math.rad(so(khop, "GioiHanTruoc", md, 25)),
		sau = math.rad(so(khop, "GioiHanSau", md, 25)),
		duong = math.rad(so(khop, "GioiHanNgangDuong", md, 12)),
		am = math.rad(so(khop, "GioiHanNgangAm", md, 12)),
	}
end

local function huy(khop)
	danhSach[khop] = nil
end

local function khungBanLe(st)
	local khop = st.khop
	if st.laBone then
		local cha = khop.Parent
		if cha and cha:IsA("Bone") then
			return cha.TransformedWorldCFrame * st.goc
		elseif cha and cha:IsA("BasePart") then
			return cha.CFrame * st.goc
		end
		return nil
	end
	local p0 = khop.Part0
	if not p0 then return nil end
	return p0.CFrame * st.goc
end

local function apDung(st)
	local xoay = CFrame.Angles(st.theta, 0, st.phi)
	if st.laBone then
		st.khop.Transform = xoay
	else
		st.khop.C0 = st.goc * xoay
	end
end

local function veNghi(st)
	if st.theta ~= 0 or st.phi ~= 0 then
		st.theta, st.phi, st.vTheta, st.vPhi = 0, 0, 0, 0
		apDung(st)
	end
	st.pTruoc = nil
end

local function capNhat(st, dt, viTriCam)
	local cf = khungBanLe(st)
	if not cf then return end
	local pos = cf.Position
	if (pos - viTriCam).Magnitude > TAM_XA then
		veNghi(st)
		return
	end
	if not st.pTruoc then
		st.pTruoc = pos
		st.vTruoc, st.vMuot, st.aMuot = Vector3.zero, Vector3.zero, Vector3.zero
		return
	end

	local v = (pos - st.pTruoc) / dt
	st.pTruoc = pos
	if v.Magnitude > VAN_TOC_DICH_CHUYEN then
		st.vTruoc, st.vMuot, st.aMuot = Vector3.zero, Vector3.zero, Vector3.zero
		return
	end
	local a = (v - st.vTruoc) / dt
	st.vTruoc = v

	local alpha = math.clamp(dt * 12, 0, 1)
	st.vMuot = st.vMuot:Lerp(v, alpha)
	st.aMuot = st.aMuot:Lerp(a, alpha)
	local aDung = st.aMuot
	if aDung.Magnitude > GIA_TOC_TOI_DA then
		aDung = aDung.Unit * GIA_TOC_TOI_DA
	end

	local F = Vector3.new(0, -st.trongLuc, 0) - st.vMuot * st.keo - aDung * st.quanTinh
	local Fl = cf:VectorToObjectSpace(F)
	-- +theta (quanh X) đưa mép dưới ra trước (-Z); +phi (quanh Z) đưa mép dưới sang +X
	local thetaDich = math.clamp(math.atan2(-Fl.Z, -Fl.Y), -st.sau, st.truoc)
	local phiDich = math.clamp(math.atan2(Fl.X, -Fl.Y), -st.am, st.duong)

	local n = math.clamp(math.ceil(dt / BUOC), 1, MAX_BUOC)
	local h = dt / n
	for _ = 1, n do
		st.vTheta += (st.k * (thetaDich - st.theta) - st.c * st.vTheta) * h
		st.theta += st.vTheta * h
		st.vPhi += (st.k * (phiDich - st.phi) - st.c * st.vPhi) * h
		st.phi += st.vPhi * h
	end
	st.theta = math.clamp(st.theta, -st.sau - 0.05, st.truoc + 0.05)
	st.phi = math.clamp(st.phi, -st.am - 0.05, st.duong + 0.05)
	apDung(st)
end

for _, w in ipairs(CollectionService:GetTagged(CH.TagVatLy)) do
	dangKy(w)
end
CollectionService:GetInstanceAddedSignal(CH.TagVatLy):Connect(dangKy)
CollectionService:GetInstanceRemovedSignal(CH.TagVatLy):Connect(huy)

local function quetBone(nhanVat)
	local function thu(d)
		if d:IsA("Bone") and string.sub(d.Name, 1, 4) == "Vat_" then
			dangKy(d)
			d.AncestryChanged:Connect(function()
				if not d:IsDescendantOf(Workspace) then huy(d) end
			end)
		end
	end
	for _, d in ipairs(nhanVat:GetDescendants()) do thu(d) end
	nhanVat.DescendantAdded:Connect(thu)
end

local function khiCoNguoiChoi(p)
	if p.Character then quetBone(p.Character) end
	p.CharacterAdded:Connect(quetBone)
end
for _, p in ipairs(Players:GetPlayers()) do khiCoNguoiChoi(p) end
Players.PlayerAdded:Connect(khiCoNguoiChoi)

RunService.RenderStepped:Connect(function(dt)
	if dt <= 0 then return end
	dt = math.min(dt, 0.1)
	local cam = Workspace.CurrentCamera
	local viTriCam = cam and cam.CFrame.Position or Vector3.zero
	for khop, st in pairs(danhSach) do
		if khop.Parent == nil then
			danhSach[khop] = nil
		else
			capNhat(st, dt, viTriCam)
		end
	end
end)
