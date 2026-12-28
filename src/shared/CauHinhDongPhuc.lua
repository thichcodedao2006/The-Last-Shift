-- CauHinhDongPhuc (ModuleScript, đặt trong ReplicatedStorage)
-- Ca Trực Cuối · Nhân vật người chơi v1.3 · 4 vai trò của đội bảo vệ (GDD 4.6), rig R15
-- Áo quần là texture Shirt / Pants (585×559). Phụ kiện là Part 3D, món treo có vật lý nhẹ.

local C = {}

C.ThuocTinhVaiTro = "VaiTro"     -- attribute trên Player, do RoleService đặt
C.VaiTroMacDinh = "ThayCung"
C.Da = Color3.fromRGB(226, 186, 148)

-- Điền id ảnh sau khi Bulk Import thư mục textures/ trong Asset Manager (0 = dùng màu trơn)
C.VaiTro = {
	ThayCung = {
		Ten = "Thầy Cúng",
		ShirtId = 72845747918649, -- textures/ThayCung_Shirt.png
		PantsId = 91458229768937, -- textures/ThayCung_Pants.png
		MauDuPhong = { Ao = Color3.fromRGB(74, 111, 168), Quan = Color3.fromRGB(30, 36, 52), Giay = Color3.fromRGB(22, 22, 24) },
		MauMu = Color3.fromRGB(32, 44, 72),
		PhuKien = { "MuKePi", "BuaGiay", "TrangHat", "BoDam", "ChumChia" },
	},
	BayCho = {
		Ten = "Bảy Chọ",
		ShirtId = 105994667296472, -- textures/BayCho_Shirt.png
		PantsId = 136212454155208, -- textures/BayCho_Pants.png
		MauDuPhong = { Ao = Color3.fromRGB(91, 134, 196), Quan = Color3.fromRGB(31, 42, 68), Giay = Color3.fromRGB(238, 238, 238) },
		PhuKien = { "BangDo", "CoiTheThao", "BoDam", "ChumChia" },
	},
	Takudo = {
		Ten = "Master Takudo",
		ShirtId = 113819761081755, -- textures/Takudo_Shirt.png
		PantsId = 118901174477366, -- textures/Takudo_Pants.png
		MauDuPhong = { Ao = Color3.fromRGB(43, 47, 56), Quan = Color3.fromRGB(26, 28, 34), Giay = Color3.fromRGB(36, 38, 44) },
		-- Không mang chìa khoá: chìa kêu lách cách, trái với "chạy êm" của role
		PhuKien = { "KhanCheMat", "KhanNinja", "BoDam" },
	},
	VuaSinhTon = {
		Ten = "Vua Sinh Tồn",
		ShirtId = 123659144195192, -- textures/VuaSinhTon_Shirt.png
		PantsId = 136373620947229, -- textures/VuaSinhTon_Pants.png
		MauDuPhong = { Ao = Color3.fromRGB(79, 90, 58), Quan = Color3.fromRGB(38, 47, 69), Giay = Color3.fromRGB(42, 33, 24) },
		MauMu = Color3.fromRGB(32, 44, 72),
		PhuKien = { "MuKePi", "VuongMien", "Balo", "DenBalo", "BoDam", "ChumChia" },
	},
}

C.Mau = {
	LuoiMu    = Color3.fromRGB(12, 12, 14),
	Vang      = Color3.fromRGB(196, 158, 52),
	Do        = Color3.fromRGB(160, 30, 34),
	GiayBua   = Color3.fromRGB(232, 200, 74),
	Go        = Color3.fromRGB(110, 66, 36),
	BangDo    = Color3.fromRGB(200, 48, 44),
	KhanNinja = Color3.fromRGB(30, 32, 38),
	Balo      = Color3.fromRGB(79, 90, 58),
	BaloDay   = Color3.fromRGB(52, 60, 38),
	KimLoai   = Color3.fromRGB(140, 140, 146),
	BoDam     = Color3.fromRGB(28, 28, 30),
	Trang     = Color3.fromRGB(235, 235, 235),
}

-- Thông số vật lý từng món treo (đọc bởi VatLyTrangPhuc). Góc theo độ.
--  DoCung: độ cứng lò xo · Giam: giảm chấn · CanGio: cản theo vận tốc · QuanTinh: theo gia tốc
--  GioiHanTruoc/Sau: vung tới trước / ra sau · GioiHanNgangDuong/Am: vung sang +X / -X
C.VatLy = {
	BuaGiay     = { DoCung = 60,  Giam = 3.5, CanGio = 0.035, QuanTinh = 0.040, GioiHanTruoc = 55, GioiHanSau = 5,  GioiHanNgangDuong = 30, GioiHanNgangAm = 30 },
	MatTrangHat = { DoCung = 90,  Giam = 6,   CanGio = 0.012, QuanTinh = 0.035, GioiHanTruoc = 30, GioiHanSau = 3,  GioiHanNgangDuong = 20, GioiHanNgangAm = 20 },
	DuoiBangDo  = { DoCung = 60,  Giam = 5,   CanGio = 0.050, QuanTinh = 0.030, GioiHanTruoc = 5,  GioiHanSau = 70, GioiHanNgangDuong = 25, GioiHanNgangAm = 25 },
	KhanNinja   = { DoCung = 40,  Giam = 3.5, CanGio = 0.060, QuanTinh = 0.030, GioiHanTruoc = 5,  GioiHanSau = 85, GioiHanNgangDuong = 35, GioiHanNgangAm = 35 },
	CoiTheThao  = { DoCung = 100, Giam = 7,   CanGio = 0.012, QuanTinh = 0.035, GioiHanTruoc = 30, GioiHanSau = 3,  GioiHanNgangDuong = 20, GioiHanNgangAm = 20 },
	DenBalo     = { DoCung = 110, Giam = 7,   CanGio = 0.012, QuanTinh = 0.035, GioiHanTruoc = 35, GioiHanSau = 35, GioiHanNgangDuong = 25, GioiHanNgangAm = 3 },
	BoDam       = { DoCung = 150, Giam = 10,  CanGio = 0.010, QuanTinh = 0.030, GioiHanTruoc = 25, GioiHanSau = 3,  GioiHanNgangDuong = 15, GioiHanNgangAm = 15 },
	ChumChia    = { DoCung = 90,  Giam = 5,   CanGio = 0.015, QuanTinh = 0.045, GioiHanTruoc = 45, GioiHanSau = 3,  GioiHanNgangDuong = 30, GioiHanNgangAm = 30 },
	MacDinhBone = { DoCung = 120, Giam = 12,  CanGio = 0.020, QuanTinh = 0.020, GioiHanTruoc = 25, GioiHanSau = 25, GioiHanNgangDuong = 12, GioiHanNgangAm = 12 },
}

C.TagVatLy = "VatLyVai"    -- CollectionService tag trên các Weld cần mô phỏng
C.ChuanHoaAvatar = true    -- đưa avatar về thân khối R15 mặc định (đầu tròn cổ điển)
C.GiuMatNguoiChoi = true   -- giữ mặt của người chơi

return C
