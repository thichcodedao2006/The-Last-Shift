--!strict
-- Defs/NightAreas · vùng người chơi VÀO ĐƯỢC theo từng đêm (map đã chia 2 vùng: Đêm 1, Đêm 2).
-- Ai chia vùng trên map thì điền file này. Hiện chỉ minimap đọc (Presentation/Minimap): ngoài vùng mở của đêm
-- hiện tại bị phủ sương đen, không thấy toà, nhãn hay dấu gì. Đêm không ghi ở đây (hoặc bảng rỗng) thì mở cả map.
--
-- Toạ độ là world X, Z (stud), Bắc ở trên như minimap. Lấy toạ độ: trong Studio đặt một Part ở góc vùng,
-- đọc Position.X và Position.Z trong Properties (bỏ Y).
-- Mỗi đêm có thể ghi một hoặc cả hai:
--   Rects    = các hộp chữ nhật { x = góc trái (X nhỏ), z = góc trên (Z nhỏ), w = rộng theo X, h = cao theo Z }
--   Polygons = các đa giác, mỗi cái là danh sách đỉnh { X, Z } đi vòng theo mép vùng (ít nhất 3 đỉnh,
--              chiều nào cũng được, không cần lặp lại đỉnh đầu). Dùng khi ranh giới xiên hoặc gấp khúc.
-- Nhiều hộp / đa giác thì vùng mở là hợp của tất cả.
--
-- Ví dụ (xoá dấu -- để dùng):
-- [1] = {
-- 	Rects = { { x = -800, z = -520, w = 600, h = 1040 } },
-- },
-- [2] = {
-- 	Polygons = {
-- 		{ { -200, -520 }, { 790, -520 }, { 790, 520 }, { 100, 520 }, { -200, 200 } },
-- 	},
-- },

export type Rect = { x: number, z: number, w: number, h: number }
export type Area = { Rects: { Rect }?, Polygons: { { { number } } }? }

-- Theo bản đồ "Minimap demo01" (ChanKhu Đêm 1). Đường cắt Khu 3:
--   Bắc x = 400 (z -520 → 30) · ngang z = 30 (x 369 → 401) · Nam x = 370 (z 30 → 540).
-- Các đỉnh ngoài cùng vượt ra ngoài mép map (±810 X, ±545 Z) cho chắc phủ hết.
local NightAreas: { [number]: Area } = {
	-- Đêm 1: chỉ phía Tây đường cắt (Khu 1 + Khu 2); Khu 3 (phần đỏ) khoá
	[1] = {
		Polygons = {
			{ { -810, -545 }, { 400, -545 }, { 400, 30 }, { 370, 30 }, { 370, 545 }, { -810, 545 } },
		},
	},
	-- Đêm 2 (bản đồ "Minimap demo02", ChanKhu Đêm 2): chỉ phía Đông đường cắt (Khu 2 + Khu 3); Khu 1 khoá.
	--   Bắc x = -218 (z -520 → 60), riêng đoạn z -256 → -128 lồi ra x = -240 (vòng hội trường, lấy gần đúng là hộp)
	--   Ngang z = 60 (x -219 → -129) · Nam x = -130 (z 60 → 540)
	[2] = {
		Polygons = {
			{
				{ -218, -545 }, { 810, -545 }, { 810, 545 }, { -130, 545 }, { -130, 60 }, { -218, 60 },
				{ -218, -128 }, { -240, -128 }, { -240, -256 }, { -218, -256 },
			},
		},
	},
}

return NightAreas
