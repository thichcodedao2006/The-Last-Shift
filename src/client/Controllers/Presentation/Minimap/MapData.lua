--!strict
-- Controllers/Presentation/Minimap/MapData (cụm K7 Trình bày, phía client)
-- Dữ liệu sơ đồ, chép từ minimap_data.json (Place 11092026_2, đọc Studio 26/11/2026 + bản đồ 07/11).
-- Trục ngang = world X, trục dọc = world Z (Bắc ở trên). 1 px ảnh nền = 1 stud.
-- Map dời hay đổi cỡ thì sửa Frame và xuất lại 4 mảnh ảnh nền; toạ độ các toà giữ theo world.

export type Rect = { x: number, z: number, w: number, h: number }

local MapData = {}

-- Khung ảnh nền: góc trên trái (minX, minZ) và cỡ (stud = px)
MapData.Frame = { minX = -805, minZ = -505, width = 1590, height = 1030 }

-- Hộp của từng toà / điểm (góc trên trái theo world X, Z). Khối tag Building trong Studio ưu tiên hơn bản quét.
MapData.Buildings = {
	["01"] = { x = -641, z = -230, w = 194, h = 81 }, -- Dãy nhà Tây
	["02"] = { x = -455, z = -134, w = 31, h = 68 }, -- Nhà học nhỏ
	["04"] = { x = -637, z = -462, w = 177, h = 158 }, -- Thao trường
	["05"] = { x = -756, z = -480, w = 82, h = 161 }, -- Sân bóng + phòng nghỉ
	["06"] = { x = -687, z = 9, w = 34, h = 51 }, -- Nhà hoang
	["07"] = { x = -354, z = -299, w = 127, h = 36 }, -- Văn phòng giáo viên
	["08"] = { x = -340, z = -260, w = 86, h = 44 }, -- Sân tennis / cầu lông
	["10"] = { x = -358, z = -217, w = 94, h = 50 }, -- Giảng đường mẫu V2
	["11"] = { x = -130.9, z = -303, w = 86.1, h = 83 }, -- Giảng đường lớn
	["12"] = { x = -212, z = -230, w = 247, h = 89 }, -- Hội trường
	["13"] = { x = -374, z = -101, w = 30, h = 24 }, -- Ô hàng ngũ + bục chỉ huy
	["14"] = { x = -154, z = -132, w = 158, h = 129 }, -- Sân cờ
	["16"] = { x = 100, z = -156, w = 119, h = 63 }, -- KTX B1
	["17"] = { x = 102, z = -43, w = 119, h = 43 }, -- KTX B2
	["18"] = { x = 257, z = -206, w = 120, h = 42 }, -- KTX B3
	["21"] = { x = 271.1, z = -91.5, w = 92.5, h = 107.5 }, -- Nhà ăn
	["23"] = { x = 419, z = -13, w = 101, h = 27 }, -- Nhà tập trung học
	["23b"] = { x = -303, z = 50, w = 21, h = 85 }, -- Nhà tập trung học (phụ)
	["24"] = { x = 636, z = -48, w = 113, h = 43 }, -- Trạm điện
	["25"] = { x = 388, z = 36, w = 127, h = 46 }, -- Dãy D
	["26"] = { x = 393, z = 82, w = 154, h = 64 }, -- Sân tập trung
	["27"] = { x = 562, z = 57, w = 102, h = 97 }, -- Nhà kho
	["28"] = { x = 402.3, z = 157.7, w = 127, h = 45 }, -- Dãy E
	["29"] = { x = 480.5, z = 244.6, w = 47, h = 39 }, -- Nhà tập trung học 2
	["30"] = { x = 560, z = 170, w = 59, h = 53 }, -- Kho quân trang
	["31"] = { x = 559, z = 231, w = 34, h = 63 }, -- Nhà công vụ
	["32"] = { x = 610, z = 335, w = 55, h = 51 }, -- TT GDQP-AN
	["33"] = { x = 294, z = 80, w = 65, h = 95 }, -- Căng tin bờ hồ
	["34"] = { x = -623, z = 391, w = 42, h = 73 }, -- Cổng chính
	["35"] = { x = -380, z = 170, w = 130, h = 120 }, -- Bãi đất ven hồ
	["36"] = { x = 482, z = -204, w = 137, h = 142 }, -- Trường bắn
	["37"] = { x = -526, z = -9, w = 27, h = 33 }, -- Nhà vệ sinh
	["38"] = { x = -620, z = -20, w = 63, h = 86 }, -- Sân tập thể lực
	["39"] = { x = -658, z = 118, w = 144, h = 179 }, -- Khu hào
	["40"] = { x = -540, z = 151, w = 125, h = 145 }, -- Khu khí tài
	["41"] = { x = -530, z = 424, w = 42, h = 39 }, -- Nhà bảo vệ
	["42"] = { x = 21, z = -314, w = 27, h = 24 }, -- Trạm gác
	["43"] = { x = -631, z = -135, w = 163, h = 109 }, -- Sân ném lựu đạn
	["44"] = { x = -460, z = 313, w = 71, h = 93 }, -- Nhà để xe
	["BX"] = { x = 597, z = 281, w = 72, h = 44 }, -- Bãi xe Khu 3
	["TN"] = { x = -101, z = -331, w = 43, h = 25 }, -- Tháp nước
} :: { [string]: Rect }

-- Khu an toàn (SafeZone) 41 · 33 · 42
MapData.SafeZones = {
	{ x = -534, z = 420, w = 50, h = 47 }, -- 41
	{ x = 290, z = 76, w = 73, h = 103 }, -- 33
	{ x = 17, z = -318, w = 35, h = 32 }, -- 42
} :: { Rect }

-- Trạm điện: chỉ hiện trên sơ đồ khi mất điện
MapData.PowerStations = {
	{ id = "06", x = -670, z = 34 },
	{ id = "24", x = 669, z = -31 },
} :: { { id: string, x: number, z: number } }

return table.freeze(MapData)
