--!strict
-- Tools/TagFoliage: gắn tag BuiCay cho cây, bụi ngoài trời để ScareService phát tiếng sột soạt, gãy cành (13/12).
-- Chạy trong Command Bar của Studio (chế độ Edit, map chung đang mở):
--      require(game.ServerScriptService.Tools.TagFoliage)()                 -- chạy thử: chỉ in, không sửa
--      require(game.ServerScriptService.Tools.TagFoliage)({ apply = true }) -- gắn thật; Ctrl+Z để hoàn tác
-- Gắn cho:
--   - Mọi Model con trực tiếp của các thư mục cây trong ROOTS (CayXanh 3 khu, cây sân KTX, bụi chuối, bụi rậm ven hồ).
--   - Model ngoài trời có tên trong NAMES ở bất kì đâu dưới CaTrucCuoi (bụi trong bồn hoa, cây trong hàng cây, cây đa).
-- Bỏ qua chậu cây trong nhà (ChauCay…): sột soạt chỉ phát ngoài trời. Model nằm trong khối tag Building cũng bỏ qua.
-- Thêm cây mới về sau: chạy lại tool, hoặc tự gắn tag BuiCay cho Model cây (Tag Editor / Properties → Tags).
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local CollectionService = game:GetService("CollectionService")

local TAG = "BuiCay"
local MAP = "CaTrucCuoi"

-- Thư mục chứa cây: mọi Model con trực tiếp đều gắn
local ROOTS = {
	"Khu1.CayXanh",
	"Khu2.CayXanh",
	"Khu3.CayXanh",
	"KTX_B1.NenSan.Cay",
	"Khu2.BuiChuoi",
	"Khu3.T3_DuongVenHo.BuiRam",
}

-- Tên Model cây, bụi rải rác (so khớp đầu tên, bỏ hậu tố _số)
local NAMES = {
	"Tree",
	"Tropical Tree",
	"MountainLaurelBush",
	"CayDa",
	"BuiChuoi",
	"BuiRam",
	"DuongXi",
}

type Options = { apply: boolean? }

local function find(root: Instance, path: string): Instance?
	local inst: Instance? = root
	for seg in string.gmatch(path, "[^%.]+") do
		inst = inst and inst:FindFirstChild(seg)
	end
	return inst
end

local function short(instance: Instance): string
	return (instance:GetFullName():gsub("^Workspace%.", ""))
end

local function insideBuilding(pos: Vector3, boxes: { BasePart }): boolean
	for _, part in boxes do
		local rel = part.CFrame:PointToObjectSpace(pos)
		local half = part.Size / 2
		if math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z then
			return true
		end
	end
	return false
end

local function named(model: Model): boolean
	for _, prefix in NAMES do
		if string.sub(model.Name, 1, #prefix) == prefix then
			return true
		end
	end
	return false
end

-- Đã có Model tổ tiên được chọn thì thôi (không gắn cả cây lẫn cành con)
local function underPicked(inst: Instance, picked: { [Instance]: boolean }): boolean
	local parent = inst.Parent
	while parent do
		if picked[parent] then
			return true
		end
		parent = parent.Parent
	end
	return false
end

return function(options: Options?)
	local apply = options ~= nil and options.apply == true
	local map = workspace:FindFirstChild(MAP)
	if map == nil then
		warn(`[TagFoliage] Không thấy workspace.{MAP}`)
		return
	end
	local boxes: { BasePart } = {}
	for _, inst in CollectionService:GetTagged("Building") do
		if inst:IsA("BasePart") then
			table.insert(boxes, inst)
		end
	end

	local picked: { [Instance]: boolean } = {}
	local list: { Model } = {}
	local function pick(model: Model)
		if picked[model] then
			return
		end
		picked[model] = true
		table.insert(list, model)
	end

	for _, path in ROOTS do
		local folder = find(map, path)
		if folder == nil then
			warn(`[TagFoliage] [BỎ QUA] Không thấy {MAP}.{path}`)
			continue
		end
		for _, child in folder:GetChildren() do
			if child:IsA("Model") then
				pick(child)
			end
		end
	end
	for i, d in map:GetDescendants() do
		if i % 5000 == 0 then
			task.wait()
		end
		if d:IsA("Model") and named(d) and not underPicked(d, picked) then
			pick(d)
		end
	end

	local counts = { tagged = 0, already = 0, indoor = 0 }
	local recording: string? = nil
	if apply then
		recording = ChangeHistoryService:TryBeginRecording("TagFoliage")
	end
	for _, model in list do
		if underPicked(model, picked) then
			continue -- Model con của một Model đã chọn (vd. cây trong hàng cây đã chọn cả hàng)
		end
		if CollectionService:HasTag(model, TAG) then
			counts.already += 1
			continue
		end
		local box, size = model:GetBoundingBox()
		local foot = box.Position - Vector3.new(0, size.Y / 2 - 1, 0)
		if insideBuilding(foot, boxes) then
			counts.indoor += 1
			print(`[TagFoliage] [BỎ QUA] Trong toà: {short(model)}`)
			continue
		end
		counts.tagged += 1
		if apply then
			CollectionService:AddTag(model, TAG)
		end
	end
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	print(
		`[TagFoliage] {if apply then "ĐÃ GẮN" else "CHẠY THỬ"}: {counts.tagged} cây cần gắn tag {TAG}, {counts.already} đã có, {counts.indoor} bỏ qua vì trong toà.`
			.. (if apply then " Ctrl+Z để hoàn tác. Nhớ lưu place." else " Gắn thật: thêm ({ apply = true }).")
	)
end
