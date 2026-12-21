--!strict
-- Controllers/Presentation/Minimap/MapData (cụm K7 Trình bày, phía client)
-- Tự sinh bởi Tools/ExportMinimap (13/12/2026 19:15) từ place "Bản đồ nhân bản của Tam v4". Sửa map thì chạy lại tool.
-- Trục ngang = world X, trục dọc = world Z (Bắc ở trên). Ảnh nền kéo phủ đúng Frame.

export type Rect = { x: number, z: number, w: number, h: number }

local MapData = {}

-- Vùng world ảnh sơ đồ phủ (ảnh 1024×670 px): nhập tay (options.frame)
MapData.Frame = {    
	minX = -806.90,
    minZ = -527.60,
    width = 1602.46,
    height = 1043.91
}

-- Hộp của từng toà / điểm (góc trên trái theo world X, Z)
MapData.Buildings = {
	["01"] = { x = -641, z = -230, w = 194, h = 81 }, -- Dãy nhà 01 · khối Building
	["02"] = { x = -455, z = -134, w = 31, h = 68 }, -- Nhà học nhỏ 02 · khối Building
	["07"] = { x = -354, z = -299, w = 127, h = 36 }, -- Văn phòng GV 07 · khối Building
	["10"] = { x = -340.5, z = -224.8, w = 81.6, h = 52.8 }, -- Giảng đường mẫu 10 · hộp bao TaskNode (ngoài trời)
	["11"] = { x = -131, z = -303, w = 86.1, h = 83 }, -- Giảng đường lớn 11 · khối Building
	["12"] = { x = -212, z = -230, w = 247, h = 89 }, -- Hội trường 12 · khối Building
	["16"] = { x = 100, z = -156, w = 119, h = 63 }, -- KTX B1 16 · khối Building
	["17"] = { x = 102, z = -43, w = 119, h = 43 }, -- KTX B2 17 · khối Building
	["18"] = { x = 257, z = -206, w = 120, h = 42 }, -- khối Building
	["21"] = { x = 271, z = -91.5, w = 92.5, h = 107.5 }, -- Nhà ăn 21 · khối Building
	["23"] = { x = 419, z = -13, w = 101, h = 27 }, -- khối Building
	["24"] = { x = 636, z = -48, w = 113, h = 43 }, -- Trạm điện 24 · khối Building
	["25"] = { x = 388, z = 36, w = 127, h = 46 }, -- khối Building
	["27"] = { x = 562, z = 57, w = 102, h = 97 }, -- Nhà kho 27 · khối Building
	["28"] = { x = 402.3, z = 157.7, w = 127, h = 45 }, -- khối Building
	["29"] = { x = 480.5, z = 244.6, w = 47, h = 39 }, -- khối Building
	["30"] = { x = 560, z = 170, w = 59, h = 53 }, -- Kho quân trang 30 · khối Building
	["31"] = { x = 559, z = 231, w = 34, h = 63 }, -- Nhà công vụ 31 · khối Building
	["32"] = { x = 610, z = 335, w = 55, h = 51 }, -- khối Building
	["33"] = { x = 294, z = 80, w = 65, h = 95 }, -- Căng tin 33 · khối Building
	["37"] = { x = -520.2, z = -4.5, w = 25.4, h = 27.9 }, -- Nhà vệ sinh 37 · hộp bao TaskNode (ngoài trời)
	["41"] = { x = -530, z = 84.9, w = 71.6, h = 47 }, -- Nhà bảo vệ 41 · khối Building
	["42"] = { x = 22.5, z = -308.5, w = 26.5, h = 22 }, -- Trạm gác 42 · đo lại theo ảnh sơ đồ (Claude 15/12: khối Building cũ lệch ~5 stud so với hình toà trên ảnh)
	["43"] = { x = -625.2, z = -131.5, w = 21, h = 21 }, -- Sân ném 43 · hộp bao TaskNode (ngoài trời)
	["44"] = { x = -301, z = 122.8, w = 91.3, h = 28.4 }, -- Nhà để xe 44 · đo lại theo GreyBox 44_NhaDeXe.KetCau (21/12: hộp bao TaskNode cũ to gấp mấy lần, phủ cả cổng chính)
} :: { [string]: Rect }

-- Khu an toàn (SafeZone)
MapData.SafeZones = {
	{ x = 300, z = 85, w = 63, h = 60 }, -- 33
	{ x = -500, z = 90, w = 43, h = 35 }, -- 41
	{ x = 25, z = -310, w = 25, h = 25 }, -- 42
} :: { Rect }

-- Trạm điện (EventStation PowerFix): chỉ hiện trên sơ đồ khi mất điện
MapData.PowerStations = {
	{ id = "06", x = -683, z = 33.5 }, -- Đêm 1: cầu dao + hộp cầu chì trong nhà hoang 06
	{ id = "24", x = 669, z = -31 }, -- Đêm 2: phòng điều khiển trạm điện 24
} :: { { id: string, x: number, z: number } }

return table.freeze(MapData)
