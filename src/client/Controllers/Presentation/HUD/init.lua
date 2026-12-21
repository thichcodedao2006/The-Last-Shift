--!strict
-- Controllers/Presentation/HUD (cụm K7 Trình bày, phía client)
-- HUD trong trận. Chỉ đọc Attribute, không tự quyết định trạng thái.
-- File này là vỏ: tạo ScreenGui, co giãn theo màn hình, rồi gọi từng phần nằm trong thư mục này:
--   Clock   · đồng hồ LED giữa mép trên
--   StartNotice · "Đang đợi người chơi khác..." + đếm ngược bắt đầu, dưới đồng hồ
--   Sanity  · ECG + số sanity góc trên phải
--   Stamina · thanh con suốt ở mép dưới
--   Teammates · avatar đồng đội dưới thanh Sanity, viền theo sanity, đếm ngược khi ngất
--   Hotbar  · ô đèn pin + 2 ô vật phẩm giữa mép dưới
--   MouseHint · "Press [Ctrl] to unlock the mouse" góc dưới phải (chỉ máy có bàn phím + chuột)
-- Task không còn nằm trên HUD: xem trong sổ giao ca (controller Presentation/Notebook, phím J).
-- Mỗi phần có LOOK riêng ở đầu file (thông số hình ảnh) và các hàm Build(ctx), Start(ctx)?, Render(dt, now), Rescale(fit)?.
-- Rojo dựng thư mục có init.lua thành một ModuleScript tên HUD, các file khác là con của nó,
-- nên Main chỉ nạp HUD làm controller; các phần con không bị nạp riêng.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Util = require(script.Util)

type Part = {
	Build: (ctx: Util.Context) -> (),
	Start: ((ctx: Util.Context) -> ())?,
	Render: (dt: number, now: number) -> (),
	Rescale: ((fit: number) -> ())?,
}

-- Thứ tự vẽ và gọi
local PARTS: { Part } = {
	require(script.Clock) :: any,
	require(script.StartNotice) :: any,
	require(script.Sanity) :: any,
	require(script.Stamina) :: any,
	require(script.Teammates) :: any,
	require(script.Hotbar) :: any,
	require(script.MouseHint) :: any,
}

local HUD = {}

local player = Players.LocalPlayer
local ctx: Util.Context
local scaled: { Util.ScaledItem } = {}

-- Co giãn theo màn hình: cả kích thước lẫn khoảng cách tới mép đều nhân cùng một tỉ lệ
local function updateScale()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local view = camera.ViewportSize
	local fit = math.min(view.X / Util.DesignSize.X, view.Y / Util.DesignSize.Y)
	for _, item in scaled do
		local k = math.clamp(fit, item.minScale, Util.MaxScale) * (item.size or 1)
		item.scale.Scale = k
		item.frame.Position = UDim2.new(item.screenPoint.X, item.offset.X * k, item.screenPoint.Y, item.offset.Y * k)
	end
	for _, part in PARTS do
		if part.Rescale then
			part.Rescale(fit)
		end
	end
end

function HUD.Init(controllers: { [string]: any })
	-- Chỉ tạo giao diện, chưa nghe gì
	local gui = Instance.new("ScreenGui")
	gui.Name = "HUD"
	gui.IgnoreGuiInset = true -- được nằm sát mép trên (giữa trên không có nút menu Roblox)
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	ctx = {
		gui = gui,
		controllers = controllers,
		nightState = nil,
		addScaled = function(item: Util.ScaledItem)
			table.insert(scaled, item)
		end,
	}
	for _, part in PARTS do
		part.Build(ctx)
	end
end

function HUD.Start()
	ctx.gui.Parent = player:WaitForChild("PlayerGui")
	ctx.nightState = ReplicatedStorage:WaitForChild("NightState")
	for _, part in PARTS do
		if part.Start then
			part.Start(ctx)
		end
	end

	updateScale()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end

	-- Mỗi frame: dấu hai chấm, nhịp tim, nhịp thở cần nhịp đều, nên vẽ lại liên tục thay vì chỉ khi Attribute đổi
	RunService.RenderStepped:Connect(function(dt: number)
		local now = os.clock()
		for _, part in PARTS do
			part.Render(dt, now)
		end
	end)
end

return HUD
