-- MacDongPhuc (Script, đặt trong ServerScriptService)
-- Ca Trực Cuối · v1.3 · mặc đồ theo vai trò (GDD 4.6) cho nhân vật R15 khi spawn.
--
-- Cần: Game Settings > Avatar > Avatar Type = R15.
-- 1. Đưa avatar về thân khối R15 mặc định (đầu tròn cổ điển), bỏ phụ kiện cá nhân.
-- 2. Gắn Shirt / Pants theo id trong CauHinhDongPhuc (chưa có id thì tô màu trơn).
-- 3. Dựng phụ kiện 3D. Món treo được hàn bằng Weld gắn tag để VatLyTrangPhuc lắc nhẹ.
-- Đổi vai trò: player:SetAttribute("VaiTro", "ThayCung" | "BayCho" | "Takudo" | "VuaSinhTon")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local CH = require(ReplicatedStorage:WaitForChild("CauHinhDongPhuc"))
local MAU = CH.Mau
local rad = math.rad

---------------------------------------------------------------------------
-- Tiện ích
---------------------------------------------------------------------------
local function taoPart(ten, size, mau, vatLieu, cha)
	local p = Instance.new("Part")
	p.Name = ten
	p.Size = size
	p.Color = mau
	p.Material = vatLieu or Enum.Material.Fabric
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.Anchored = false
	p.CastShadow = size.Magnitude > 0.9
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = cha
	return p
end

local function taoTru(ten, dai, duongKinh, mau, vatLieu, cha)
	local p = taoPart(ten, Vector3.new(dai, duongKinh, duongKinh), mau, vatLieu, cha)
	p.Shape = Enum.PartType.Cylinder -- trục X; xoay 90° quanh Z để dựng đứng
	return p
end

local function taoCau(ten, d, mau, vatLieu, cha)
	local p = taoPart(ten, Vector3.new(d, d, d), mau, vatLieu, cha)
	p.Shape = Enum.PartType.Ball
	return p
end

local DUNG = CFrame.Angles(0, 0, rad(90))

local function han(p0, p1, c0, c1)
	local w = Instance.new("Weld")
	w.Name = "Han_" .. p1.Name
	w.Part0 = p0
	w.Part1 = p1
	w.C0 = c0
	w.C1 = c1 or CFrame.identity
	w.Parent = p1
	return w
end

-- Món treo: bản lề ở mép trên, gắn tag vật lý
local function hanTreo(p0, p1, viTriBanLe, thongSo)
	local w = han(p0, p1, viTriBanLe, CFrame.new(0, p1.Size.Y / 2, 0))
	for k, v in pairs(thongSo) do
		w:SetAttribute(k, v)
	end
	CollectionService:AddTag(w, CH.TagVatLy)
	return w
end

-- Vòng quanh đầu ghép từ nhiều đoạn. Góc 0 là phía trước (-Z), tăng theo chiều kim đồng hồ nhìn từ trên.
local function vong(p0, f, ten, banKinh, y, cao, day, mau, soDoan, gocTu, gocDen)
	soDoan = soDoan or 12
	gocTu = gocTu or 0
	gocDen = gocDen or 360
	local buoc = (gocDen - gocTu) / soDoan
	local dai = 2 * banKinh * math.tan(rad(buoc) / 2) + 0.02
	for i = 0, soDoan - 1 do
		local g = rad(gocTu + (i + 0.5) * buoc)
		local seg = taoPart(ten, Vector3.new(dai, cao, day), mau, Enum.Material.Fabric, f)
		han(p0, seg, CFrame.new(math.sin(g) * banKinh, y, -math.cos(g) * banKinh) * CFrame.Angles(0, -g, 0))
	end
end

local function co(vt, ten)
	return table.find(vt.PhuKien, ten) ~= nil
end

---------------------------------------------------------------------------
-- Thân, áo, quần
---------------------------------------------------------------------------
local function chuanHoa(humanoid)
	if not CH.ChuanHoaAvatar then return end
	local ok, cu = pcall(function() return humanoid:GetAppliedDescription() end)
	local d = Instance.new("HumanoidDescription")
	if ok and cu and CH.GiuMatNguoiChoi then
		d.Face = cu.Face
	end
	-- 0 = bộ phận R15 mặc định (thân khối bo cạnh, đầu tròn cổ điển)
	d.Head, d.Torso, d.LeftArm, d.RightArm, d.LeftLeg, d.RightLeg = 0, 0, 0, 0, 0, 0
	d.HeightScale, d.WidthScale, d.DepthScale, d.HeadScale = 1, 1, 1, 1
	d.BodyTypeScale, d.ProportionScale = 0, 0
	d.Shirt, d.Pants, d.GraphicTShirt = 0, 0, 0
	d.HatAccessory, d.HairAccessory, d.FaceAccessory = "", "", ""
	d.NeckAccessory, d.ShouldersAccessory, d.FrontAccessory = "", "", ""
	d.BackAccessory, d.WaistAccessory = "", ""
	-- ApplyDescription thay mới Head: cất đồ của các service khác (đèn pin) ra chỗ khác rồi gắn lại
	local GIU_TREN_DAU = { "FlashlightAttachment" }
	local character = humanoid.Parent
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local headCu = character and character:FindFirstChild("Head")
	local cat = {}
	if headCu and root then
		for _, ten in ipairs(GIU_TREN_DAU) do
			local vat = headCu:FindFirstChild(ten)
			if vat then
				vat.Parent = root
				table.insert(cat, vat)
			end
		end
	end
	pcall(function() humanoid:ApplyDescription(d) end)
	local headMoi = character and character:FindFirstChild("Head")
	for _, vat in ipairs(cat) do
		if headMoi and vat.Parent then
			vat.Parent = headMoi
		end
	end
end

local function macQuanAo(character, vt)
	for _, c in ipairs(character:GetChildren()) do
		if c:IsA("Shirt") or c:IsA("Pants") or c:IsA("ShirtGraphic") then c:Destroy() end
	end
	local coAo = (vt.ShirtId or 0) ~= 0
	local coQuan = (vt.PantsId or 0) ~= 0
	if coAo then
		local s = Instance.new("Shirt")
		s.Name = "AoVaiTro"
		s.ShirtTemplate = "rbxassetid://" .. tostring(vt.ShirtId)
		s.Parent = character
	end
	if coQuan then
		local p = Instance.new("Pants")
		p.Name = "QuanVaiTro"
		p.PantsTemplate = "rbxassetid://" .. tostring(vt.PantsId)
		p.Parent = character
	end
	local da = vt.Da or CH.Da
	local dp = vt.MauDuPhong
	local ao = coAo and da or dp.Ao
	local quan = coQuan and da or dp.Quan
	local giay = coQuan and da or dp.Giay
	local bang = {
		Head = da, UpperTorso = ao, LowerTorso = quan,
		LeftUpperArm = ao, LeftLowerArm = ao, RightUpperArm = ao, RightLowerArm = ao,
		LeftHand = da, RightHand = da,
		LeftUpperLeg = quan, LeftLowerLeg = quan, RightUpperLeg = quan, RightLowerLeg = quan,
		LeftFoot = giay, RightFoot = giay,
	}
	for ten, mau in pairs(bang) do
		local p = character:FindFirstChild(ten)
		if p and p:IsA("BasePart") then p.Color = mau end
	end
	local bc = character:FindFirstChildOfClass("BodyColors")
	if bc then bc:Destroy() end
end

---------------------------------------------------------------------------
-- Phụ kiện 3D. Mỗi hàm nhận (character, vt, f). Toạ độ tính từ tâm bộ phận.
---------------------------------------------------------------------------
local PK = {}

function PK.MuKePi(c, vt, f)
	local head = c:FindFirstChild("Head")
	if not head then return end
	local W, top = head.Size.X, head.Size.Y / 2
	local mau = vt.MauMu or Color3.fromRGB(32, 44, 72)
	local vanh = taoTru("Mu_Vanh", 0.3, W * 1.08, mau, Enum.Material.Fabric, f)
	han(head, vanh, CFrame.new(0, top + 0.05, 0.02) * DUNG)
	local dinh = taoTru("Mu_Dinh", 0.14, W * 1.24, mau, Enum.Material.Fabric, f)
	han(head, dinh, CFrame.new(0, top + 0.27, 0.03) * CFrame.Angles(rad(6), 0, 0) * DUNG)
	local luoi = taoPart("Mu_LuoiTrai", Vector3.new(W * 0.92, 0.06, 0.48), MAU.LuoiMu, Enum.Material.SmoothPlastic, f)
	han(head, luoi, CFrame.new(0, top - 0.04, -(W * 0.54 + 0.18)) * CFrame.Angles(rad(-14), 0, 0))
	if not co(vt, "VuongMien") then
		local huy = taoPart("Mu_HuyHieu", Vector3.new(0.26, 0.28, 0.06), MAU.Vang, Enum.Material.Metal, f)
		han(head, huy, CFrame.new(0, top + 0.07, -(W * 0.54 + 0.02)))
	end
end

-- Vua Sinh Tồn: vương miện vàng trên mũ (HUD của role cũng là vương miện, GDD 4.6)
function PK.VuongMien(c, vt, f)
	local head = c:FindFirstChild("Head")
	if not head then return end
	local W, top = head.Size.X, head.Size.Y / 2
	local z = -(W * 0.54 + 0.03)
	local de = taoPart("VuongMien_De", Vector3.new(0.36, 0.08, 0.05), MAU.Vang, Enum.Material.Metal, f)
	han(head, de, CFrame.new(0, top + 0.02, z))
	for i, x in ipairs({ -0.13, 0, 0.13 }) do
		local gai = taoPart("VuongMien_Gai" .. i, Vector3.new(0.07, i == 2 and 0.16 or 0.12, 0.04), MAU.Vang, Enum.Material.Metal, f)
		han(head, gai, CFrame.new(x, top + (i == 2 and 0.14 or 0.12), z))
	end
	local ngoc = taoPart("VuongMien_Ngoc", Vector3.new(0.06, 0.05, 0.03), MAU.Do, Enum.Material.Neon, f)
	han(head, ngoc, CFrame.new(0, top + 0.02, z - 0.03))
end

-- Thầy Cúng: lá bùa vàng treo dưới lưỡi trai, lắc theo bước chân
function PK.BuaGiay(c, vt, f)
	local head = c:FindFirstChild("Head")
	if not head then return end
	local W, top = head.Size.X, head.Size.Y / 2
	local bua = taoPart("BuaGiay", Vector3.new(0.2, 0.55, 0.015), MAU.GiayBua, Enum.Material.Fabric, f)
	hanTreo(head, bua, CFrame.new(-0.28, top - 0.07, -(W * 0.54 + 0.3)), CH.VatLy.BuaGiay)
	for i, y in ipairs({ 0.14, 0.0, -0.14 }) do
		local net = taoPart("BuaGiay_Net" .. i, Vector3.new(0.13, 0.025, 0.005), MAU.Do, Enum.Material.SmoothPlastic, f)
		han(bua, net, CFrame.new(0, y, -0.01))
	end
	local doc = taoPart("BuaGiay_NetDoc", Vector3.new(0.025, 0.4, 0.005), MAU.Do, Enum.Material.SmoothPlastic, f)
	han(bua, doc, CFrame.new(0, 0, -0.011))
end

-- Thầy Cúng: tràng hạt gỗ quanh cổ + tua đỏ
function PK.TrangHat(c, vt, f)
	local ut = c:FindFirstChild("UpperTorso")
	if not ut then return end
	local U = ut.Size
	for i = 0, 15 do
		local g = rad(i * 360 / 16)
		local truoc = math.max(0, math.cos(g))
		local hat = taoCau("TrangHat_Hat", 0.16, MAU.Go, Enum.Material.Wood, f)
		han(ut, hat, CFrame.new(math.sin(g) * 0.62, U.Y / 2 + 0.02 - 0.25 * truoc, -math.cos(g) * (U.Z / 2 + 0.05)))
	end
	local day = taoPart("TrangHat_Mat", Vector3.new(0.03, 0.22, 0.03), MAU.Go, Enum.Material.Fabric, f)
	hanTreo(ut, day, CFrame.new(0, U.Y / 2 - 0.3, -(U.Z / 2 + 0.08)), CH.VatLy.MatTrangHat)
	local tua = taoPart("TrangHat_Tua", Vector3.new(0.1, 0.18, 0.06), MAU.Do, Enum.Material.Fabric, f)
	han(day, tua, CFrame.new(0, -0.19, 0))
end

-- Bảy Chọ: băng đô đỏ, nút buộc sau gáy, 2 đuôi bay khi chạy
function PK.BangDo(c, vt, f)
	local head = c:FindFirstChild("Head")
	if not head then return end
	local W, top = head.Size.X, head.Size.Y / 2
	local y = top * 0.35
	vong(head, f, "BangDo", W / 2 + 0.04, y, 0.16, 0.05, MAU.BangDo, 14)
	local nut = taoPart("BangDo_Nut", Vector3.new(0.2, 0.16, 0.08), MAU.BangDo, Enum.Material.Fabric, f)
	han(head, nut, CFrame.new(0, y, W / 2 + 0.07))
	for i, x in ipairs({ -0.08, 0.08 }) do
		local duoi = taoPart("BangDo_Duoi" .. i, Vector3.new(0.12, 0.45, 0.02), MAU.BangDo, Enum.Material.Fabric, f)
		hanTreo(head, duoi, CFrame.new(x, y - 0.02, W / 2 + 0.1) * CFrame.Angles(0, 0, rad(x > 0 and 8 or -8)), CH.VatLy.DuoiBangDo)
	end
end

-- Bảy Chọ: còi thể thao đeo cổ
function PK.CoiTheThao(c, vt, f)
	local ut = c:FindFirstChild("UpperTorso")
	if not ut then return end
	local U = ut.Size
	local day = taoPart("CoiTheThao", Vector3.new(0.035, 0.55, 0.035), MAU.Trang, Enum.Material.Fabric, f)
	hanTreo(ut, day, CFrame.new(0.18, U.Y / 2 - 0.02, -(U.Z / 2 + 0.05)), CH.VatLy.CoiTheThao)
	local coi = taoPart("CoiTheThao_Coi", Vector3.new(0.12, 0.08, 0.2), MAU.KimLoai, Enum.Material.Metal, f)
	han(day, coi, CFrame.new(0, -0.3, -0.05))
end

-- Master Takudo: khăn che nửa dưới mặt
function PK.KhanCheMat(c, vt, f)
	local head = c:FindFirstChild("Head")
	if not head then return end
	local W, top = head.Size.X, head.Size.Y / 2
	vong(head, f, "KhanCheMat", W / 2 + 0.035, -top * 0.42, 0.42, 0.04, MAU.KhanNinja, 12, -110, 110)
end

-- Master Takudo: khăn buộc đầu, 2 đuôi dài bay sau gáy
function PK.KhanNinja(c, vt, f)
	local head = c:FindFirstChild("Head")
	if not head then return end
	local W, top = head.Size.X, head.Size.Y / 2
	local y = top * 0.45
	vong(head, f, "KhanNinja", W / 2 + 0.035, y, 0.14, 0.04, MAU.KhanNinja, 14)
	local nut = taoPart("KhanNinja_Nut", Vector3.new(0.18, 0.15, 0.08), MAU.KhanNinja, Enum.Material.Fabric, f)
	han(head, nut, CFrame.new(0, y, W / 2 + 0.07))
	for i, x in ipairs({ -0.09, 0.09 }) do
		local duoi = taoPart("KhanNinja_Duoi" .. i, Vector3.new(0.13, 0.9, 0.02), MAU.KhanNinja, Enum.Material.Fabric, f)
		hanTreo(head, duoi, CFrame.new(x, y - 0.02, W / 2 + 0.1) * CFrame.Angles(0, 0, rad(x > 0 and 6 or -6)), CH.VatLy.KhanNinja)
	end
end

-- Vua Sinh Tồn: ba lô sau lưng + quai trước ngực
function PK.Balo(c, vt, f)
	local ut = c:FindFirstChild("UpperTorso")
	if not ut then return end
	local U = ut.Size
	local zs = U.Z / 2
	local than = taoPart("Balo_Than", Vector3.new(1.15, 1.05, 0.45), MAU.Balo, Enum.Material.Fabric, f)
	han(ut, than, CFrame.new(0, -0.05, zs + 0.235))
	local nap = taoPart("Balo_Nap", Vector3.new(1.17, 0.32, 0.47), MAU.BaloDay, Enum.Material.Fabric, f)
	han(ut, nap, CFrame.new(0, 0.42, zs + 0.245))
	local tui = taoPart("Balo_Tui", Vector3.new(0.8, 0.4, 0.08), MAU.BaloDay, Enum.Material.Fabric, f)
	han(ut, tui, CFrame.new(0, -0.3, zs + 0.5))
	for _, x in ipairs({ -0.5, 0.5 }) do
		local quai = taoPart("Balo_Quai", Vector3.new(0.16, 1.45, 0.04), MAU.BaloDay, Enum.Material.Fabric, f)
		han(ut, quai, CFrame.new(x, 0.02, -(zs + 0.02)))
		local vai = taoPart("Balo_QuaiVai", Vector3.new(0.16, 0.04, U.Z + 0.06), MAU.BaloDay, Enum.Material.Fabric, f)
		han(ut, vai, CFrame.new(x, U.Y / 2 + 0.02, 0))
	end
end

-- Vua Sinh Tồn: đèn pin dự phòng treo bên phải ba lô
function PK.DenBalo(c, vt, f)
	local ut = c:FindFirstChild("UpperTorso")
	if not ut then return end
	local U = ut.Size
	local den = taoPart("DenBalo", Vector3.new(0.14, 0.4, 0.14), MAU.BoDam, Enum.Material.SmoothPlastic, f)
	hanTreo(ut, den, CFrame.new(0.62, 0.25, U.Z / 2 + 0.235), CH.VatLy.DenBalo)
	local kinh = taoPart("DenBalo_Kinh", Vector3.new(0.12, 0.03, 0.12), Color3.fromRGB(255, 220, 140), Enum.Material.Neon, f)
	han(den, kinh, CFrame.new(0, -0.21, 0))
end

-- Bộ đàm kẹp đai trước hông phải (+X), không sát cạnh hông để tay R15 không xuyên vào
function PK.BoDam(c, vt, f)
	local lt = c:FindFirstChild("LowerTorso")
	if not lt then return end
	local L = lt.Size
	local bd = taoPart("BoDam", Vector3.new(0.3, 0.55, 0.14), MAU.BoDam, Enum.Material.SmoothPlastic, f)
	hanTreo(lt, bd, CFrame.new(0.75, 0.12, -(L.Z / 2 + 0.13)), CH.VatLy.BoDam)
	local ang = taoPart("BoDam_Anten", Vector3.new(0.05, 0.3, 0.05), MAU.BoDam, Enum.Material.SmoothPlastic, f)
	han(bd, ang, CFrame.new(0.09, 0.42, 0))
	local den = taoPart("BoDam_Den", Vector3.new(0.04, 0.04, 0.02), Color3.fromRGB(60, 220, 90), Enum.Material.Neon, f)
	han(bd, den, CFrame.new(-0.08, 0.2, -0.075))
end

-- Chùm chìa khoá trước hông trái (-X)
function PK.ChumChia(c, vt, f)
	local lt = c:FindFirstChild("LowerTorso")
	if not lt then return end
	local L = lt.Size
	local mang = taoPart("ChumChia", Vector3.new(0.2, 0.3, 0.05), MAU.KimLoai, Enum.Material.Metal, f)
	mang.Transparency = 1
	hanTreo(lt, mang, CFrame.new(-0.55, -0.05, -(L.Z / 2 + 0.1)), CH.VatLy.ChumChia)
	local vongChia = taoTru("ChumChia_Vong", 0.03, 0.16, MAU.KimLoai, Enum.Material.Metal, f)
	han(mang, vongChia, CFrame.new(0, 0.1, 0) * CFrame.Angles(0, rad(90), 0))
	for i, goc in ipairs({ -18, 0, 20 }) do
		local k = taoPart("ChumChia_Chia" .. i, Vector3.new(0.05, 0.22, 0.02), i == 2 and MAU.Vang or MAU.KimLoai, Enum.Material.Metal, f)
		han(mang, k, CFrame.new(0, 0.02, 0) * CFrame.Angles(0, 0, rad(goc)) * CFrame.new(0, -0.1, 0))
	end
end

---------------------------------------------------------------------------
-- Mặc đồ cho một nhân vật
---------------------------------------------------------------------------
local dangMac = {}

local function macDo(player, character)
	if dangMac[character] then return end
	dangMac[character] = true

	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		warn("[MacDongPhuc] Nhân vật không phải R15, bỏ qua:", character:GetFullName())
		dangMac[character] = nil
		return
	end
	if not character:IsDescendantOf(workspace) then
		character.AncestryChanged:Wait()
	end

	local yeuCau = player:GetAttribute(CH.ThuocTinhVaiTro)
	local tenVt = yeuCau
	if not CH.VaiTro[tenVt] then tenVt = CH.VaiTroMacDinh end
	local vt = CH.VaiTro[tenVt]

	chuanHoa(humanoid)
	if not character.Parent then
		dangMac[character] = nil
		return
	end
	macQuanAo(character, vt)

	local cu = character:FindFirstChild("PhuKienVaiTro")
	if cu then cu:Destroy() end
	local f = Instance.new("Folder")
	f.Name = "PhuKienVaiTro"
	character:WaitForChild("Head", 5)
	character:WaitForChild("UpperTorso", 5)
	for _, ten in ipairs(vt.PhuKien) do
		local ham = PK[ten]
		if ham then
			local ok, err = pcall(ham, character, vt, f)
			if not ok then warn("[MacDongPhuc] Lỗi phụ kiện", ten, err) end
		end
	end
	f.Parent = character
	character:SetAttribute("VaiTro", tenVt)
	dangMac[character] = nil
	-- Vai trò đổi trong lúc đang mặc thì tín hiệu đổi đã bị bỏ qua ở trên: mặc lại theo vai trò mới
	if player:GetAttribute(CH.ThuocTinhVaiTro) ~= yeuCau then
		macDo(player, character)
	end
end

local function khiCoNguoiChoi(player)
	player.CharacterAdded:Connect(function(character)
		task.defer(macDo, player, character)
	end)
	if player.Character then
		task.defer(macDo, player, player.Character)
	end
	player:GetAttributeChangedSignal(CH.ThuocTinhVaiTro):Connect(function()
		local c = player.Character
		if c then macDo(player, c) end
	end)
end

Players.PlayerAdded:Connect(khiCoNguoiChoi)
for _, p in ipairs(Players:GetPlayers()) do
	khiCoNguoiChoi(p)
end
