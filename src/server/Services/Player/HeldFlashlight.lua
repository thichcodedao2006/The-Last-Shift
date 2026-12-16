--!strict
-- Services/Player/HeldFlashlight (cụm K3 Người chơi) · đèn pin cầm tay trái (góp ý 11/12 #2, #10; Nam 16/12)
-- Đèn pin cầm ở TAY TRÁI, tay phải để cầm đồ (ItemService, bấm 1 / 2). Chỉ hiện và giơ tay khi đèn BẬT
-- (Attribute FlashlightOn của Player, phím F); tắt đèn thì cất đi: model ẩn, CamDenPin = false, tay trái hạ.
-- Chỉ là hình: ánh sáng vẫn do FlashlightService (đèn trên đầu, mọi người thấy) và Controllers/Player/Flashlight
-- (đèn bám camera của mình) lo, phím F như cũ. Tư thế giơ tay trái do client Controllers/Player/HandPose lo
-- (đọc Attribute CamDenPin trên character), không dùng Tool nên Animate mặc định không giơ tay phải nữa.
--   - Mẫu: ServerStorage.TaiSan.DenPinCamTay (Tool có Handle, lấy từ "Advanced Flashlight" ở place Tài sản vật phẩm).
--     Chỉ lấy phần hình: chuyển con của Tool sang một Model, gỡ script, Remote đi kèm. Không có mẫu thì cảnh báo một lần.
--   - Handle hàn vào LeftHand ở LeftGripAttachment, xoay theo Grip của Tool (giống cách Roblox hàn Tool vào tay phải).
--   - Đèn trong mẫu (SpotLight, Beam) tắt hẳn để không sáng gấp đôi; SurfaceLight ở mặt kính sáng theo đèn
--     thật trên đầu (Hotspot của FlashlightService), nên chớp pin yếu, chập đèn cũng thấy ở tay.
--   - Nhẹ (Massless), không va chạm, không chặn tia nhìn.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local HeldFlashlight = {}

local TEMPLATE_FOLDER = "TaiSan"
local TEMPLATE_NAME = "DenPinCamTay"
local MODEL_NAME = "DenPinTayTrai"
local POSE_ATTRIBUTE = "CamDenPin" -- trên character: client giơ tay trái (HandPose)
local HEAD_ATTACHMENT = "FlashlightAttachment" -- FlashlightService tạo trong Head, chứa SpotLight "Hotspot"
local LENS_EVERY = 0.1 -- giây giữa hai lần dò đèn thật để bật tắt mặt kính

type Held = { model: Model, lenses: { Light }, parts: { [BasePart]: number }, shown: boolean? }

local held: { [Player]: Held } = {}
local show: (p: Player) -> ()
local warned = false

local function template(): Tool?
	local folder = ServerStorage:FindFirstChild(TEMPLATE_FOLDER)
	local tool = folder and folder:FindFirstChild(TEMPLATE_NAME)
	if tool and tool:IsA("Tool") and tool:FindFirstChild("Handle") then
		return tool
	end
	if not warned then
		warned = true
		warn(`[HeldFlashlight] Thiếu Tool ServerStorage.{TEMPLATE_FOLDER}.{TEMPLATE_NAME} (có Handle): nhân vật không cầm đèn`)
	end
	return nil
end

-- Bản sao sạch của mẫu: chỉ phần hình trong một Model, gỡ script, tắt đèn trong mẫu, giữ SurfaceLight mặt kính
local function makeModel(source: Tool): (Model, { Light })
	local copy = source:Clone()
	local model = Instance.new("Model")
	model.Name = MODEL_NAME
	for _, child in copy:GetChildren() do
		child.Parent = model
	end
	copy:Destroy()
	local lenses: { Light } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("TouchTransmitter") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = false
			d.Massless = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
		elseif d:IsA("SurfaceLight") then
			d.Enabled = false
			table.insert(lenses, d)
		elseif d:IsA("Light") or d:IsA("Beam") then
			d.Enabled = false
		end
	end
	return model, lenses
end

local function headLit(character: Model): boolean
	local head = character:FindFirstChild("Head")
	local attachment = head and head:FindFirstChild(HEAD_ATTACHMENT)
	local hotspot = attachment and attachment:FindFirstChild("Hotspot")
	return hotspot ~= nil and hotspot:IsA("Light") and hotspot.Enabled
end

-- Đèn bật thì hiện model và giơ tay trái (CamDenPin = true), tắt thì ẩn và hạ tay
show = function(p: Player)
	local h = held[p]
	local character = p.Character
	if h == nil or character == nil or h.model.Parent ~= character then
		return
	end
	local on = p:GetAttribute("FlashlightOn") == true
	if h.shown == on then
		return
	end
	h.shown = on
	for part, transparency in h.parts do
		part.Transparency = if on then transparency else 1
	end
	if not on then
		for _, lens in h.lenses do
			lens.Enabled = false
		end
	end
	character:SetAttribute(POSE_ATTRIBUTE, on)
end

local function give(p: Player, character: Model)
	local source = template()
	if source == nil then
		return
	end
	local old = held[p]
	if old then
		old.model:Destroy()
		held[p] = nil
	end
	local hand = character:WaitForChild("LeftHand", 5)
	local grip = hand and hand:WaitForChild("LeftGripAttachment", 5)
	if hand == nil or not hand:IsA("BasePart") or grip == nil or not grip:IsA("Attachment") or character.Parent == nil then
		return
	end
	local model, lenses = makeModel(source)
	local handle = model:FindFirstChild("Handle")
	if handle == nil or not handle:IsA("BasePart") then
		model:Destroy()
		return
	end
	local weld = Instance.new("Weld")
	weld.Name = "LeftGrip"
	weld.Part0 = hand
	weld.Part1 = handle
	weld.C0 = grip.CFrame
	weld.C1 = source.Grip
	weld.Parent = handle
	model.Parent = character
	local parts: { [BasePart]: number } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			parts[d] = d.Transparency
		end
	end
	held[p] = { model = model, lenses = lenses, parts = parts, shown = nil }
	character:SetAttribute(POSE_ATTRIBUTE, false)
	show(p)
end

-- MacDongPhuc (ApplyDescription) thay mới tay sau khi spawn: hàn lại đèn vào LeftHand mới
local function watchHands(p: Player, character: Model)
	character.ChildAdded:Connect(function(child)
		if child.Name == "LeftHand" then
			task.defer(give, p, character)
		end
	end)
end

local function watch(p: Player)
	p:GetAttributeChangedSignal("FlashlightOn"):Connect(function()
		show(p)
	end)
	p.CharacterAdded:Connect(function(character)
		watchHands(p, character)
		give(p, character)
	end)
	if p.Character then
		watchHands(p, p.Character)
		task.spawn(give, p, p.Character)
	end
end

function HeldFlashlight.Start()
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		watch(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		held[p] = nil
	end)

	-- Mặt kính sáng theo đèn thật trên đầu
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed < LENS_EVERY then
			return
		end
		elapsed = 0
		for p, h in held do
			local character = p.Character
			show(p) -- phòng khi đổi đèn lúc model chưa gắn xong
			local lit = h.shown == true and character ~= nil and h.model.Parent == character and headLit(character)
			for _, lens in h.lenses do
				if lens.Enabled ~= lit then
					lens.Enabled = lit
				end
			end
		end
	end)
end

return HeldFlashlight
