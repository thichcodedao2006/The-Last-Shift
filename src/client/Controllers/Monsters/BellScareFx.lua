--!strict
-- Cảnh hù 2D khi bấm chuông kho quân trang đủ số lần (Sinh 25/12). Config.Bell.Scare.
-- Server World/BellService gửi Fx "BellScare" cho đúng người bấm: màn hình chớp đen, khuôn mặt mắt trống rỗng lao kín màn hình
-- cùng tiếng STOP, bàn tay viết chữ STOP đập vào màn hình, tối đen rồi mờ dần về game.
-- Ảnh và tiếng nạp sẵn lúc vào game để cảnh hiện ra ngay.
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local BellScareFx = {}

local SOUND = "Hu_ChuongStop"
local STEP = "BellScareFx"
local DISPLAY_ORDER = 90 -- trên mọi UI của game
local ASPECT = 0.75 -- ảnh 768 × 1024
local WARM_SECONDS = 1 -- vẽ thử ảnh cỡ 2 px cho máy đẩy sẵn lên card màn hình
local FLASH = Color3.fromRGB(58, 67, 80)

-- Vị trí tính theo chiều cao màn hình, 0 là giữa
type Pose = { alpha: number, x: number, y: number, scale: number, turn: number }

local player = Players.LocalPlayer
local controllers: { [string]: any } = {}
local gui: ScreenGui
local back: Frame
local flash: Frame
local layers: { [string]: ImageLabel } = {}
local playing = false

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function part(t: number, from: number, seconds: number): number
	return math.clamp((t - from) / seconds, 0, 1)
end

local function jitter(amount: number): number
	return (math.random() * 2 - 1) * amount
end

local function cover(name: string, color: Color3, z: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ZIndex = z
	frame.Parent = gui
	return frame
end

local function layer(name: string, image: string, z: number)
	local label = Instance.new("ImageLabel")
	label.Name = name
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.BackgroundTransparency = 1
	label.ImageTransparency = 1
	label.Image = image
	label.ZIndex = z
	label.Parent = gui
	layers[name] = label
end

local function build()
	local images = Config.Bell.Scare.Images
	gui = Instance.new("ScreenGui")
	gui.Name = "BellScare"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = DISPLAY_ORDER
	gui.Enabled = false
	back = cover("Black", Color3.new(0, 0, 0), 1)
	flash = cover("Flash", FLASH, 2)
	layer("Ghost", images.Scream, 3)
	layer("Opening", images.Opening, 4)
	layer("Scream", images.Scream, 5)
	layer("Hand", images.Hand, 6)
	gui.Parent = player:WaitForChild("PlayerGui")
end

local function put(name: string, pose: Pose?, fade: number)
	local label = layers[name]
	if pose == nil then
		label.ImageTransparency = 1
		return
	end
	local height = gui.AbsoluteSize.Y
	label.ImageTransparency = 1 - pose.alpha * fade
	label.Size = UDim2.fromOffset(height * ASPECT * pose.scale, height * pose.scale)
	label.Position = UDim2.new(0.5, pose.x * height, 0.5, pose.y * height)
	label.Rotation = pose.turn
end

local function draw(t: number)
	local c = Config.Bell.Scare
	local fade = 1 - part(t, c.EndAt, c.FadeSeconds)
	local opening: Pose? = nil
	local scream: Pose? = nil
	local ghost: Pose? = nil
	local hand: Pose? = nil
	local glare = 0
	if t >= c.FaceAt and t < c.BlackAt then
		local u = t - c.FaceAt
		local rush = part(u, 0, c.LungeSeconds)
		local shake = lerp(c.Shake, c.Shake * 0.3, part(u, 0, 0.6))
		local scale = lerp(0.54, 1.5, rush * rush) + 0.22 * part(u, c.LungeSeconds, 1.4)
		local behind = part(t, c.HandAt, 0.12) -- bàn tay tới thì mặt chìm vào tối
		local face = {
			alpha = 1 - 0.55 * behind,
			x = jitter(shake),
			y = jitter(shake) - 0.04 * rush,
			scale = scale,
			turn = jitter(shake * 60),
		}
		if u < 0.05 then
			opening = face
		else
			scream = face
		end
		ghost = { alpha = 0.38 * (1 - behind), x = jitter(shake * 2.4), y = jitter(shake), scale = scale * 1.06, turn = jitter(2) }
		glare = 0.85 * (1 - part(u, 0, 0.35))
		if t >= c.HandAt then
			local slam = part(t, c.HandAt, 0.1)
			local shiver = 0.03 * (1 - part(t, c.HandAt + 0.1, 0.4)) + 0.005
			hand = {
				alpha = 1,
				x = lerp(0.34, 0, slam) + jitter(shiver),
				y = lerp(0.6, 0.02, slam) + jitter(shiver),
				scale = lerp(0.35, 1.28, slam * slam) + 0.05 * part(t, c.HandAt + 0.1, 0.7),
				turn = lerp(24, -4, slam) + jitter(shiver * 40),
			}
		end
	end
	back.BackgroundTransparency = 1 - fade
	flash.BackgroundTransparency = 1 - glare
	put("Opening", opening, fade)
	put("Scream", scream, fade)
	put("Ghost", ghost, fade)
	put("Hand", hand, fade)
end

local function play()
	if playing or gui == nil then
		return
	end
	playing = true
	local c = Config.Bell.Scare
	local started = os.clock()
	local screamed = false
	draw(0)
	gui.Enabled = true
	RunService:BindToRenderStep(STEP, Enum.RenderPriority.Last.Value, function()
		local t = os.clock() - started
		if not screamed and t >= c.SoundAt then
			screamed = true
			controllers.Audio.PlayStinger(SOUND)
		end
		if t >= c.EndAt + c.FadeSeconds then
			RunService:UnbindFromRenderStep(STEP)
			gui.Enabled = false
			playing = false
			return
		end
		draw(t)
	end)
end

local function warm()
	local images: { Instance } = {}
	for _, label in layers do
		table.insert(images, label)
	end
	ContentProvider:PreloadAsync(images)
	if playing then
		return
	end
	for _, label in layers do
		label.Size = UDim2.fromOffset(2, 2)
		label.ImageTransparency = 0.98
	end
	gui.Enabled = true
	task.wait(WARM_SECONDS)
	if not playing then
		gui.Enabled = false
	end
end

function BellScareFx.Init(c: { [string]: any })
	controllers = c
end

function BellScareFx.Start()
	build()
	Net.OnClient("Fx", function(kind: any)
		if kind == "BellScare" then
			play()
		end
	end)
	controllers.Audio.WarmStinger(SOUND)
	task.spawn(warm)
end

return BellScareFx
