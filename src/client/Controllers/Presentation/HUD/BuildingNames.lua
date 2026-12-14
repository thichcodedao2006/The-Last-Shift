--!strict
-- Controllers/Presentation/HUD/BuildingNames (cụm K7 Trình bày, phía client)
-- Tên toà HIỂN THỊ trên UI (sổ giao ca, bảng giao ca, mini game), tiếng Anh theo minimap mới (13/12/2026).
-- Chỉ đổi chữ hiện cho người chơi: mã toà (Attribute Building / BuildingId), tên trên map và Defs.Buildings giữ nguyên.
-- Muốn đổi tên một toà thì sửa đúng một dòng ở bảng dưới. Toà không có trong bảng thì UI ghi "Building <mã>".
-- Dùng: local BuildingNames = require(script.Parent.HUD.BuildingNames)   -- (từ Controllers/Presentation)
--       BuildingNames.Get("12") --> "Assembly Hall"

local NAMES: { [string]: string } = {
	-- Khu 1 · Tây
	["01"] = "West Block", -- Dãy nhà Tây
	["02"] = "Classroom", -- Nhà học nhỏ
	["04"] = "Training Ground", -- Thao trường
	["05"] = "Football Field", -- Sân bóng + phòng nghỉ
	["06"] = "Abandoned House", -- Nhà hoang
	["07"] = "Staff Office", -- Văn phòng giáo viên
	["08"] = "Tennis", -- Sân tennis / cầu lông
	["10"] = "Lecture Hall", -- Giảng đường mẫu
	["13"] = "Parade Square", -- Ô hàng ngũ + bục chỉ huy
	["34"] = "Main Gate", -- Cổng chính
	["37"] = "Restrooms", -- Nhà vệ sinh
	["41"] = "Guard House", -- Nhà bảo vệ
	["43"] = "Grenade Range", -- Sân ném lựu đạn
	["44"] = "Garage", -- Nhà để xe / bãi xe

	-- Khu 2 · Trung tâm
	["11"] = "Main Hall", -- Giảng đường lớn
	["12"] = "Assembly Hall", -- Hội trường
	["14"] = "Flag Square", -- Sân cờ
	["16"] = "Dorm B1", -- KTX B1
	["17"] = "Dorm B2", -- KTX B2
	["18"] = "Dorm B3", -- KTX B3
	["21"] = "Mess Hall", -- Nhà ăn
	["33"] = "Lakeside Canteen", -- Căng tin bờ hồ
	["42"] = "Sentry Post", -- Trạm gác
	["TN"] = "Water Tower", -- Tháp nước

	-- Khu 3 · Đông Nam
	["24"] = "Power Station", -- Trạm điện
	["25"] = "Block D", -- Dãy D
	["26"] = "Assembly Yard", -- Sân tập trung
	["27"] = "Warehouse", -- Nhà kho
	["28"] = "Block E", -- Dãy E
	["29"] = "Study Hall", -- Nhà tập trung học 2
	["30"] = "Uniform Store", -- Kho quân trang
	["31"] = "Staff Quarters", -- Nhà công vụ
	["32"] = "Defense Center", -- TT GDQP-AN
	["36"] = "Shooting Range", -- Trường bắn
	["BX"] = "Parking", -- Bãi xe Khu 3
}
-- Không có trên minimap mới: 23, 23b, 35, 38, 39, 40, KTX (TatDenPha trong TaskDefs vẫn ghi toà "KTX")

local BuildingNames = {}

BuildingNames.Names = table.freeze(NAMES)

-- Tên hiển thị của một mã toà
function BuildingNames.Get(code: string): string
	return NAMES[code] or ("Building " .. code)
end

return table.freeze(BuildingNames)
