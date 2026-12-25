--!strict
-- Vẽ biểu tượng đơn sắc bằng các nét bo tròn (Frame + UICorner), không cần tải ảnh. Dùng cho nút trên điện thoại.
-- Toạ độ trên khung 100×100: { x1, y1, x2, y2, độ dày? }. Head = { x, y, đường kính } (chấm tròn, bỏ trống cũng được)
local IconDraw = {}

export type Icon = { Head: { number }?, Stroke: number, Lines: { { number } } }

IconDraw.Run = {
	Head = { 63, 22, 15 },
	Stroke = 8,
	Lines = {
		{ 57, 36, 47, 57 }, -- thân ngả về trước
		{ 57, 37, 41, 35 }, { 41, 35, 33, 47 }, -- tay sau
		{ 57, 37, 65, 49 }, { 65, 49, 77, 45 }, -- tay trước
		{ 47, 57, 62, 65 }, { 62, 65, 58, 82 }, -- chân trước
		{ 47, 57, 39, 71 }, { 39, 71, 23, 71 }, -- chân sau
	},
} :: Icon

-- Hai dấu giày so le: bước nhẹ
IconDraw.Slow = {
	Stroke = 21,
	Lines = {
		{ 34, 43, 36, 55, 21 }, { 38, 72, 38, 74, 17 }, -- giày trái: mũi, gót
		{ 66, 25, 64, 37, 21 }, { 62, 54, 62, 56, 17 }, -- giày phải
	},
} :: Icon

-- Bàn tay chỉ ngón trỏ: chạm để tương tác
IconDraw.Hand = {
	Stroke = 11,
	Lines = {
		{ 44, 24, 44, 62, 12 }, -- ngón trỏ
		{ 56, 48, 56, 62, 11 }, { 66, 51, 66, 64, 11 }, { 76, 55, 76, 66, 10 }, -- ba ngón gập
		{ 29, 57, 43, 73, 11 }, -- ngón cái
		{ 53, 68, 66, 68, 30 }, -- lòng bàn tay
	},
} :: Icon

-- Vẽ vào parent (khung vuông cạnh size px), trả về các nét để đổi màu sau
function IconDraw.Draw(parent: Instance, icon: Icon, size: number, color: Color3, zIndex: number): { Frame }
	local k = size / 100
	local parts: { Frame } = {}
	local function part(x: number, y: number, w: number, h: number, rotation: number)
		local f = Instance.new("Frame")
		f.Name = "Line"
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromOffset(x * k, y * k)
		f.Size = UDim2.fromOffset(w * k, h * k)
		f.Rotation = rotation
		f.BorderSizePixel = 0
		f.BackgroundColor3 = color
		f.ZIndex = zIndex
		f.Parent = parent
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = f
		table.insert(parts, f)
	end
	local head = icon.Head
	if head then
		part(head[1], head[2], head[3], head[3], 0)
	end
	for _, l in icon.Lines do
		local dx, dy = l[3] - l[1], l[4] - l[2]
		local thick = l[5] or icon.Stroke
		part((l[1] + l[3]) / 2, (l[2] + l[4]) / 2, math.sqrt(dx * dx + dy * dy) + thick, thick, math.deg(math.atan2(dy, dx)))
	end
	return parts
end

return IconDraw
