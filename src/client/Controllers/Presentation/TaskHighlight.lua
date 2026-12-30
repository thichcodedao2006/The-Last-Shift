--!strict
-- Controllers/Presentation/TaskHighlight (cụm K7 Trình bày, phía client)
-- Viền vàng quanh vật thật (ObjectValue Vat) của TaskNode thuộc bước đang mở, để người chơi biết chỗ nào cần làm task.
--   Đọc tag TaskStep (TaskService gắn cho node của bước đang mở, gỡ khi node xong hoặc task lùi bước),
--   nên chỉ node làm được ngay mới có viền; node của bước sau trong chuỗi chưa sáng.
--   Roblox chỉ vẽ tối đa 31 Highlight cùng lúc (Interaction dùng 1 cho viền trắng), nên giữ một bộ
--   Highlight cố định và gán cho các node gần nhân vật nhất, tính lại mỗi RefreshSeconds.
--   Node có Attribute VienXuyenTuong = true (vật nằm khuất trong phòng, vd cửa phòng máy, micro Hội trường)
--   thì viền thấy xuyên tường khi nhân vật trong Config.TaskHighlight.SeeThroughRange; ngoài bán kính đó như node thường.
--   Việc đồng đội đang cầm (ActiveTask của họ) có viền hồng nhạt, chỉ hiện khi nhân vật mình trong bán kính
--   SeeThroughRange × TeammateScale; vật vừa của mình vừa của đồng đội thì giữ viền vàng (Tiến 30/12).
--   Chỉ đổi trên client, không gửi gì lên server.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local TaskHighlight = {}

local TAG = "TaskStep"
local BOARD_TAG = "TaskBoard" -- bảng giao việc: có viền để người chơi biết chỗ nhận task, trừ lúc đang cầm việc chưa xong (góp ý 11/12 #22)

-- Thông số hình ảnh, không phải số cân bằng game
local LOOK = {
	Color = Color3.fromRGB(255, 210, 60),
	TeammateColor = Color3.fromRGB(255, 182, 203), -- hồng nhạt: chỗ làm của việc đồng đội đang cầm
	OutlineTransparency = 0,
	FillTransparency = 1, -- chỉ viền, không tô kín
	DepthMode = Enum.HighlightDepthMode.Occluded, -- khuất sau tường thì không thấy, tránh lộ vị trí xuyên tường
	MaxCount = 24, -- chừa chỗ cho Highlight khác (viền trắng của Interaction, FX)
	RefreshSeconds = 0.5,
}

local player = Players.LocalPlayer

local nodes: { [Instance]: true } = {}
local pool: { Highlight } = {}
local elapsed = 0

local function positionOf(instance: Instance): Vector3?
	if instance:IsA("BasePart") then
		return instance.Position
	elseif instance:IsA("Model") then
		return instance:GetPivot().Position
	end
	return nil
end

-- TaskNode là Part ẩn; vật thật để viền nằm ở ObjectValue "Vat" (World Contract).
-- Highlight chỉ viền được Model hoặc BasePart: Vat là Folder (cả một phòng) hay chưa stream tới thì bỏ qua
local function visualOf(node: Instance): Instance?
	local vat = node:FindFirstChild("Vat")
	local target = if vat and vat:IsA("ObjectValue") then vat.Value else nil
	if target and (target:IsA("Model") or target:IsA("BasePart")) and target:IsDescendantOf(workspace) then
		return target
	end
	return nil
end

local function refresh()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local origin = if root then root.Position else workspace.CurrentCamera.CFrame.Position

	-- Chỉ viền node thuộc việc mình đang cầm (Player.ActiveTask do TaskClaim ghi; "" là chưa nhận)
	local active = player:GetAttribute("ActiveTask")
	local mine = if typeof(active) == "string" then active else ""

	-- Việc đồng đội đang cầm: viền hồng, chỉ trong bán kính nhỏ hơn quanh mình
	local theirs: { [string]: true } = {}
	for _, other in Players:GetPlayers() do
		local id = other:GetAttribute("ActiveTask")
		if other ~= player and typeof(id) == "string" and id ~= "" and id ~= mine then
			theirs[id] = true
		end
	end
	local teammateRange = Config.TaskHighlight.SeeThroughRange * Config.TaskHighlight.TeammateScale

	local list: { { node: Instance, distance: number, teammate: boolean } } = {}
	for node in nodes do
		local position = positionOf(node)
		local id = node:GetAttribute("TaskId")
		if position and typeof(id) == "string" and node:IsDescendantOf(workspace) then
			local distance = (position - origin).Magnitude
			if mine ~= "" and id == mine then
				table.insert(list, { node = node, distance = distance, teammate = false })
			elseif theirs[id] and distance <= teammateRange then
				table.insert(list, { node = node, distance = distance, teammate = true })
			end
		end
	end
	-- Việc của mình trước, rồi tới gần nhất: đồng đội không chiếm mất Highlight của mình
	table.sort(list, function(a, b)
		if a.teammate ~= b.teammate then
			return b.teammate
		end
		return a.distance < b.distance
	end)

	-- Nhiều node có thể chung một vật: mỗi vật chỉ một Highlight
	local adornees: { Instance } = {}
	local seeThrough: { [Instance]: true } = {} -- vật được viền xuyên tường
	local pink: { [Instance]: true } = {} -- vật thuộc việc của đồng đội
	local seen: { [Instance]: true } = {}
	-- Bảng giao việc có viền (trừ lúc bị tắt tương tác, hoặc mình đang cầm việc chưa xong: viền vàng lúc đó chỉ
	-- dành cho chỗ cần làm), đặt trước để không bị node khác chiếm chỗ
	local busy = false
	if mine ~= "" then
		local state = ReplicatedStorage:FindFirstChild("NightState")
		local tasks = state and state:FindFirstChild("Tasks")
		local row = tasks and tasks:FindFirstChild(mine)
		busy = row ~= nil and row:GetAttribute("Done") ~= true
	end
	for _, board in (if busy then {} else CollectionService:GetTagged(BOARD_TAG)) do
		if #adornees >= #pool then
			break
		end
		if (board:IsA("BasePart") or board:IsA("Model")) and board:IsDescendantOf(workspace)
			and board:GetAttribute("InteractDisabled") ~= true and not seen[board] then
			seen[board] = true
			table.insert(adornees, board)
		end
	end
	for _, entry in list do
		if #adornees >= #pool then
			break
		end
		local visual = visualOf(entry.node)
		if visual and not seen[visual] then
			seen[visual] = true
			table.insert(adornees, visual)
			if entry.teammate then
				pink[visual] = true
			end
			if entry.node:GetAttribute("VienXuyenTuong") == true
				and entry.distance <= Config.TaskHighlight.SeeThroughRange then
				seeThrough[visual] = true
			end
		end
	end
	for index, highlight in pool do
		local adornee = adornees[index]
		if highlight.Adornee ~= adornee then
			highlight.Adornee = adornee
		end
		local depth = if adornee and seeThrough[adornee] then Enum.HighlightDepthMode.AlwaysOnTop else LOOK.DepthMode
		if highlight.DepthMode ~= depth then
			highlight.DepthMode = depth
		end
		local color = if adornee and pink[adornee] then LOOK.TeammateColor else LOOK.Color
		if highlight.OutlineColor ~= color then
			highlight.OutlineColor = color
		end
	end
end

local function onAdded(node: Instance)
	nodes[node] = true
	elapsed = LOOK.RefreshSeconds -- vẽ ngay ở frame sau
end

local function onRemoved(node: Instance)
	nodes[node] = nil
	elapsed = LOOK.RefreshSeconds
end

function TaskHighlight.Start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "TaskHighlights"
	gui.ResetOnSpawn = false
	for _ = 1, LOOK.MaxCount do
		local highlight = Instance.new("Highlight")
		highlight.FillTransparency = LOOK.FillTransparency
		highlight.OutlineColor = LOOK.Color
		highlight.OutlineTransparency = LOOK.OutlineTransparency
		highlight.DepthMode = LOOK.DepthMode
		highlight.Adornee = nil
		highlight.Parent = gui
		table.insert(pool, highlight)
	end
	gui.Parent = player:WaitForChild("PlayerGui")

	CollectionService:GetInstanceAddedSignal(TAG):Connect(onAdded)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(onRemoved)
	for _, node in CollectionService:GetTagged(TAG) do
		onAdded(node)
	end
	-- Nhận việc mới hoặc xong việc: vẽ lại ngay, không chờ nhịp RefreshSeconds
	player:GetAttributeChangedSignal("ActiveTask"):Connect(function()
		elapsed = LOOK.RefreshSeconds
	end)

	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed >= LOOK.RefreshSeconds then
			elapsed = 0
			refresh()
		end
	end)
end

return TaskHighlight
