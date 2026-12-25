--!strict
-- Controllers/Presentation/MinigameUI (cụm K7 Trình bày, phía client)
-- Giao diện các mini game của task, tách riêng khỏi HUD: ScreenGui riêng "MinigameUI" nằm trên HUD.
-- File này là vỏ: tạo ScreenGui, co giãn theo màn hình, rồi gọi từng mini game nằm trong thư mục này:
--   Rhythm · Canh nhịp (tắt tủ loa, thay cầu chì); bản chơi thử mở bằng lệnh chat /mg
--   Twist  · Vặn MG1 (khoá vòi); mở khi server giao mini game MG1, bản chơi thử: lệnh chat /van
--   Wipe   · Lau MG3 (xoá bảng); mở khi server giao mini game MG3, bản chơi thử: lệnh chat /lau
--   Find   · Tìm đúng MG4 (treo chìa xe); mở khi server giao mini game MG4, bản chơi thử: lệnh chat /tim
--   Pull   · Kéo cần MG5 (kéo cầu dao tắt đèn pha); mở khi server giao mini game MG5, bản chơi thử: lệnh chat /keo
--   Gauge  · Giữ kim MG6 (nạp bình chữa cháy); mở khi server giao mini game MG6, bản chơi thử: lệnh chat /kim
--   Shelf  · Xếp MG7 (xếp hồ sơ lên kệ); mở khi server giao mini game MG7, bản chơi thử: lệnh chat /xep
--   Lockpick · Bẻ khoá MG8 (mở cửa bị khoá sẵn); bản chơi thử: lệnh chat /bekhoa
--   Tune   · Dò sóng MG9 (radio trực ban, Đêm 2); bản chơi thử: lệnh chat /tune
--   Count  · Đếm thùng MG12 (kiểm kê kho 27, Đêm 2); bản chơi thử: lệnh chat /count
--   Papers · Soát giấy tờ MG10 (soát hồ sơ kho 30, Đêm 2); bản chơi thử: lệnh chat /papers
--   Fold   · Gấp chăn MG11 (dọn phòng TĐ9 KTX 25, Đêm 2); bản chơi thử: lệnh chat /fold
--   Repair · Sửa tủ điện MG13 (thay cầu chì khi cúp điện, tắt tủ điện); bản chơi thử: lệnh chat /suadien
-- Mỗi mini game có LOOK riêng ở đầu file và các hàm Build(ctx), Start(ctx)?, Render(dt, now), giống các phần của HUD.
-- Rojo dựng thư mục có init.lua thành một ModuleScript tên MinigameUI; các file khác là con của nó nên Main
-- chỉ nạp MinigameUI làm controller. Hàm và kiểu chung lấy từ HUD/Util qua MinigameUI/Util.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Util = require(script.Util)

type Game = {
	Build: (ctx: Util.Context) -> (),
	Start: ((ctx: Util.Context) -> ())?,
	Render: (dt: number, now: number) -> (),
}

local GAMES: { Game } = {
	require(script.Rhythm) :: any,
	require(script.Twist) :: any,
	require(script.Wipe) :: any,
	require(script.Find) :: any,
	require(script.Pull) :: any,
	require(script.Gauge) :: any,
	require(script.Shelf) :: any,
	require(script.Lockpick) :: any,
	require(script.Tune) :: any,
	require(script.Count) :: any,
	require(script.Papers) :: any,
	require(script.Fold) :: any,
	require(script.Repair) :: any,
}

local TOUCH_MIN_SCALE = 0.8 -- màn cảm ứng: panel không nhỏ hơn bấy nhiêu lần cỡ thiết kế, để ngón tay bấm được
local SCREEN_MARGIN = 8 -- px: panel luôn cách mép màn hình ít nhất bấy nhiêu
local DISPLAY_ORDER = 5 -- nằm trên HUD (HUD để mặc định 0)

local MinigameUI = {}

local player = Players.LocalPlayer
local ctx: Util.Context
local scaled: { Util.ScaledItem } = {}

-- Màn cảm ứng: phóng panel cho vừa ngón tay nhưng luôn nằm trọn trong màn hình (điện thoại ngang chỉ cao
-- khoảng 390 px, không ép thì dải trên có nút Exit bị trôi ra ngoài). Trả về tỉ lệ và toạ độ y của điểm neo
local function fitTouch(item: Util.ScaledItem, view: Vector2, k: number): (number, number)
	local size = Vector2.new(item.frame.Size.X.Offset, item.frame.Size.Y.Offset)
	k = math.max(k, TOUCH_MIN_SCALE)
	if size.X > 0 and size.Y > 0 then
		k = math.min(k, (view.X - SCREEN_MARGIN * 2) / size.X, (view.Y - SCREEN_MARGIN * 2) / size.Y)
	end
	local above = size.Y * k * item.frame.AnchorPoint.Y -- phần panel nằm trên điểm neo
	local low = SCREEN_MARGIN + above
	local high = math.max(low, view.Y - SCREEN_MARGIN - (size.Y * k - above))
	return k, math.clamp(view.Y * item.screenPoint.Y + item.offset.Y * k, low, high)
end

-- Co giãn theo màn hình, cùng cách tính với HUD
local function updateScale()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local view = camera.ViewportSize
	local fit = math.min(view.X / Util.DesignSize.X, view.Y / Util.DesignSize.Y)
	for _, item in scaled do
		local k = math.clamp(fit, item.minScale, Util.MaxScale) * (item.size or 1)
		local offsetY = item.offset.Y * k
		if Util.isTouch() then
			local y
			k, y = fitTouch(item, view, k)
			offsetY = y - view.Y * item.screenPoint.Y
		end
		item.scale.Scale = k
		item.frame.Position = UDim2.new(item.screenPoint.X, item.offset.X * k, item.screenPoint.Y, offsetY)
	end
end

function MinigameUI.Init(controllers: { [string]: any })
	-- Chỉ tạo giao diện, chưa nghe gì
	local gui = Instance.new("ScreenGui")
	gui.Name = "MinigameUI"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = DISPLAY_ORDER
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	ctx = {
		gui = gui,
		controllers = controllers,
		nightState = nil,
		addScaled = function(item: Util.ScaledItem)
			table.insert(scaled, item)
		end,
	}
	for _, g in GAMES do
		g.Build(ctx)
	end
end

function MinigameUI.Start()
	ctx.gui.Parent = player:WaitForChild("PlayerGui")
	for _, g in GAMES do
		if g.Start then
			g.Start(ctx)
		end
	end

	updateScale()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end

	RunService.RenderStepped:Connect(function(dt: number)
		local now = os.clock()
		for _, g in GAMES do
			g.Render(dt, now)
		end
	end)
end

return MinigameUI
