--!strict
-- Services/World/FurnitureBlocker (cụm World, server)
-- Chặn người chơi bước lên bàn, ghế, giường. Humanoid tự bước lên vật thấp hơn khoảng HipHeight
-- nên đặt một khối vô hình TRÊN mặt mỗi món (cùng bề ngang, cao Config.Furniture.BlockHeight):
-- không còn chỗ đứng trên mặt đồ thì không bước lên được. Gầm bàn, gầm giường vẫn trống.
--   - Món được chặn: Model trong Workspace/CaTrucCuoi có tên bắt đầu bằng một tiền tố trong
--     Config.Furniture.NamePrefixes và chữ kế tiếp là chữ hoa, số hoặc "_" (Ban, BanHoc, Ghe_2, GiuongSat;
--     không ăn BangTin). Thêm món khác: gắn tag ChanLeo. Bỏ một món: Attribute ChanLeo = false trên nó.
--   - Khối: CanCollide nhưng CanQuery = false, CanTouch = false: tia nhìn quái, đèn pin, camera,
--     nhắm "E" xuyên qua như không có.
-- Lệnh debug: /debug chanleo (hiện / ẩn khối màu đỏ để kiểm).
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local FurnitureBlocker = {}

local TAG = "ChanLeo"
local FOLDER_NAME = "_ChanLeo"
local SCAN_BATCH = 2000 -- số vật quét mỗi frame

local services: any
local folder: Folder? = nil
local blocks: { BasePart } = {}
local done: { [Instance]: boolean } = {}
local visible = false

local function nameMatches(name: string): boolean
	for _, prefix in Config.Furniture.NamePrefixes do
		if name == prefix then
			return true
		end
		if string.sub(name, 1, #prefix) == prefix then
			local nextChar = string.sub(name, #prefix + 1, #prefix + 1)
			if string.match(nextChar, "[%u%d_]") then
				return true
			end
		end
	end
	return false
end

local function wanted(instance: Instance): boolean
	if instance:GetAttribute(TAG) == false then
		return false
	end
	if CollectionService:HasTag(instance, TAG) then
		return true
	end
	return instance:IsA("Model") and nameMatches(instance.Name)
end

local function boundsOf(instance: Instance): (CFrame?, Vector3?)
	if instance:IsA("Model") then
		if instance:FindFirstChildWhichIsA("BasePart", true) == nil then
			return nil, nil
		end
		local cf, size = instance:GetBoundingBox()
		return cf, size
	elseif instance:IsA("BasePart") then
		return instance.CFrame, instance.Size
	end
	return nil, nil
end

-- Hộp đứng thẳng bao món đồ: trục đứng luôn là trục đứng của thế giới, chỉ xoay quanh trục đứng.
-- Cần vì mesh nhập từ Blender hay bị xoay -90° quanh X: lúc đó trục Y của GetBoundingBox nằm ngang,
-- dùng thẳng sẽ đẩy khối ra bên cạnh món đồ.
local function uprightBounds(cf: CFrame, size: Vector3): (CFrame, Vector3)
	local axes = { cf.RightVector, cf.UpVector, cf.LookVector }
	local upIndex = 1
	for i = 2, 3 do
		if math.abs(axes[i].Y) > math.abs(axes[upIndex].Y) then
			upIndex = i -- trục nào gần phương thẳng đứng nhất là trục đứng thật của món đồ
		end
	end
	local side = axes[if upIndex == 1 then 2 else 1]
	local flat = Vector3.new(side.X, 0, side.Z)
	local yaw = if flat.Magnitude > 1e-3 then math.atan2(-flat.Z, flat.X) else 0
	local frame = CFrame.new(cf.Position) * CFrame.Angles(0, yaw, 0)
	-- đo lại 8 góc hộp cũ trong khung đứng thẳng
	local half = size / 2
	local lo = Vector3.new(math.huge, math.huge, math.huge)
	local hi = -lo
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				local corner = frame:PointToObjectSpace(cf:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz)))
				lo = lo:Min(corner)
				hi = hi:Max(corner)
			end
		end
	end
	return frame * CFrame.new((lo + hi) / 2), hi - lo
end

-- Hộp đứng thẳng bao các part CÓ va chạm của món đồ. Part CanCollide = false (ghế xoay trang trí,
-- nhãn, dây điện…) không tính: người chơi vốn đi xuyên được, khối chặn không được lấn ra chỗ đó.
-- Món không có part va chạm nào thì không chặn.
local function collidingBounds(instance: Instance): (CFrame?, Vector3?)
	local parts: { BasePart } = {}
	if instance:IsA("BasePart") then
		if instance.CanCollide then
			table.insert(parts, instance)
		end
	else
		for _, d in instance:GetDescendants() do
			if d:IsA("BasePart") and d.CanCollide then
				table.insert(parts, d)
			end
		end
	end
	if #parts == 0 then
		return nil, nil
	end
	local refCf, refSize = boundsOf(instance)
	if refCf == nil or refSize == nil then
		return nil, nil
	end
	local frame = uprightBounds(refCf, refSize) -- chỉ dùng hướng xoay quanh trục đứng của món đồ
	local lo = Vector3.new(math.huge, math.huge, math.huge)
	local hi = -lo
	for _, part in parts do
		local half = part.Size / 2
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local corner = frame:PointToObjectSpace(part.CFrame:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz)))
					lo = lo:Min(corner)
					hi = hi:Max(corner)
				end
			end
		end
	end
	return frame * CFrame.new((lo + hi) / 2), hi - lo
end

local function addBlock(instance: Instance)
	if done[instance] or folder == nil or not instance:IsDescendantOf(workspace) then
		return
	end
	if instance:GetAttribute(TAG) == false then
		return
	end
	local parent = instance.Parent
	while parent and parent ~= workspace do
		if done[parent] then
			return -- món cha đã có khối (vd Model "Ban" chứa "Ghe")
		end
		parent = parent.Parent
	end
	local frame, box = collidingBounds(instance)
	if frame == nil or box == nil then
		return
	end
	local f = Config.Furniture
	if math.max(box.X, box.Z) > f.MaxFootprint then
		-- Quá to cho một khối: bộ bàn ghế có dù, cụm bàn trà → tách ra chặn từng món con.
		-- Một khối liền mà quá to (ghế đá vòng quanh chòi) thì bỏ, không chặn: hộp sẽ lấp cả lối vào.
		if instance:IsA("Model") then
			for _, child in instance:GetChildren() do
				if child:IsA("Model") or child:IsA("BasePart") then
					addBlock(child)
				end
			end
		end
		return
	end
	done[instance] = true
	local height = f.BlockHeight
	local pad = f.FootprintPadding
	local block = Instance.new("Part")
	block.Name = "ChanLeo_" .. instance.Name
	block.Anchored = true
	block.CanCollide = true
	block.CanQuery = false
	block.CanTouch = false
	block.CastShadow = false
	block.Transparency = if visible then 0.6 else 1
	block.Color = Color3.fromRGB(255, 60, 60)
	block.Size = Vector3.new(box.X + pad * 2, box.Y + height, box.Z + pad * 2)
	block.CFrame = frame * CFrame.new(0, height / 2, 0) -- từ đáy món đồ lên tới mặt + height, theo phương thẳng đứng
	block.Parent = folder
	table.insert(blocks, block)
end

function FurnitureBlocker.Init(s: { [string]: any })
	services = s
end

function FurnitureBlocker.Start()
	local newFolder = Instance.new("Folder")
	newFolder.Name = FOLDER_NAME
	newFolder.Parent = workspace
	folder = newFolder

	task.spawn(function()
		local root = workspace:WaitForChild("CaTrucCuoi")
		local scanned = 0
		for _, instance in root:GetDescendants() do
			if wanted(instance) then
				addBlock(instance)
			end
			scanned += 1
			if scanned % SCAN_BATCH == 0 then
				task.wait()
			end
		end
		for _, instance in CollectionService:GetTagged(TAG) do
			if instance:GetAttribute(TAG) ~= false then
				addBlock(instance)
			end
		end
		print(`[FurnitureBlocker] Đặt {#blocks} khối chặn trên bàn, ghế, giường`)
	end)
	CollectionService:GetInstanceAddedSignal(TAG):Connect(function(instance: Instance)
		if instance:GetAttribute(TAG) ~= false then
			addBlock(instance)
		end
	end)

	services.DebugService.Register("chanleo", function(_p: Player)
		visible = not visible
		for _, block in blocks do
			block.Transparency = if visible then 0.6 else 1
		end
		print(`[FurnitureBlocker] {#blocks} khối · {if visible then "hiện" else "ẩn"}`)
	end)
end

return FurnitureBlocker