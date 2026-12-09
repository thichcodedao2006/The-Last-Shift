--!strict
-- Shared/Defs/ItemDefs: 8 món đồ hỗ trợ theo GDD 2.6. Số (giá, thời gian, bán kính) nằm ở Config.Items.
-- Id là mã ItemService ghi vào Attribute Item1/Item2 và là khoá icon của HUD; không đổi khi thay model thật.
-- Models: tên Model trong ServerStorage.ItemModels, rơi ra thì bốc ngẫu nhiên một cái; rỗng hoặc thiếu thì
-- dùng khối tạm Fallback (khối màu đúng cỡ cầm tay, GDD 2.6).

export type ItemDef = {
	Id: string,
	Name: string,
	Models: { string },
	Fallback: { Color: Color3, Size: Vector3, Shape: Enum.PartType },
}

local function def(id: string, name: string, models: { string }, color: Color3, size: Vector3, shape: Enum.PartType?): ItemDef
	return {
		Id = id,
		Name = name,
		Models = models,
		Fallback = { Color = color, Size = size, Shape = shape or Enum.PartType.Block },
	}
end

local Items: { [string]: ItemDef } = {
	ChaiThuyTinh = def("ChaiThuyTinh", "Chai thuỷ tinh", { "ChaiThuyTinh_Trang", "ChaiThuyTinh_Xanh" },
		Color3.fromRGB(120, 190, 140), Vector3.new(0.7, 2.3, 0.7), Enum.PartType.Cylinder),
	PinDuPhong = def("PinDuPhong", "Pin dự phòng", { "PinDuPhong" },
		Color3.fromRGB(30, 40, 55), Vector3.new(0.3, 1.2, 1.7)),
	NuocTangLuc = def("NuocTangLuc", "Nước tăng lực", { "NuocTangLuc" },
		Color3.fromRGB(40, 150, 235), Vector3.new(1.2, 0.6, 0.6), Enum.PartType.Cylinder),
	BangCoChan = def("BangCoChan", "Băng cổ chân", { "BangCoChan" },
		Color3.fromRGB(200, 170, 140), Vector3.new(0.6, 1.2, 0.6), Enum.PartType.Cylinder),
	ChiaVanNang = def("ChiaVanNang", "Chìa vạn năng", { "ChiaVanNang" },
		Color3.fromRGB(190, 160, 90), Vector3.new(1.6, 0.2, 0.6)),
	-- Chưa có model riêng: tạm dùng chung model với Băng cổ chân (báo Art)
	BangGac = def("BangGac", "Băng gạc", { "BangGac" },
		Color3.fromRGB(240, 240, 240), Vector3.new(0.6, 1.2, 0.6), Enum.PartType.Cylinder),
	-- Chưa có model pháo sáng: tạm dùng đèn cắm trại DenBao (báo Art)
	PhaoSang = def("PhaoSang", "Pháo sáng", { "DenBao" },
		Color3.fromRGB(230, 60, 50), Vector3.new(0.4, 1.6, 0.4), Enum.PartType.Cylinder),
	-- Model PhaoChuot trong place là cây thánh giá to 4×6 stud, sai món: dùng khối tạm tới khi có model (báo Art)
	PhaoChuot = def("PhaoChuot", "Pháo chuột", {},
		Color3.fromRGB(200, 30, 30), Vector3.new(1.2, 0.4, 0.4), Enum.PartType.Cylinder),
}

for id, item in Items do
	assert(item.Id == id, `[ItemDefs] Khoá {id} khác Id {item.Id}`)
	table.freeze(item.Fallback)
	table.freeze(item.Models)
	table.freeze(item)
end

return table.freeze(Items)
