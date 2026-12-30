--!strict
-- Controllers/Presentation/TaskHighlight (cụm K7 Trình bày, phía client)
-- Viền vàng quanh vật thật (ObjectValue Vat) của TaskNode thuộc bước đang mở, để người chơi biết chỗ nào cần làm task.
--   Đọc tag TaskStep (TaskService gắn cho node của bước đang mở, gỡ khi node xong hoặc task lùi bước),
--   nên chỉ node làm được ngay mới có viền; node của bước sau trong chuỗi chưa sáng.
--   Roblox chỉ vẽ tối đa 31 Highlight cùng lúc (Interaction dùng 1 cho viền trắng), nên giữ một bộ
--   Highlight cố định và gán cho các node gần nhân vật nhất, tính lại mỗi RefreshSeconds.
--   Node có Attribute VienXuyenTuong = true (vật nằm khuất trong phòng, vd cửa phòng máy, micro Hội trường)
--   thì viền thấy xuyên tường khi nhân vật trong Config.TaskHighlight.SeeThroughRange; ngoài bán kính đó như node thường.
--   Việc người khác đang cầm (NightState.Tasks/<mã>.OwnerId do TaskClaim ghi) cũng có viền, màu lấy trong
--   LOOK.OtherColors (Tiến 30/12: một màu hồng nhạt cho mọi đồng đội; thêm màu vào bảng thì mỗi việc một màu), chỉ hiện
--   khi mình trong bán kính SeeThroughRange × TeammateScale. Màu vàng chỉ dành cho việc của mình; việc chưa ai nhận
--   thì không có viền.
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
	Color = Color3.fromRGB(255, 210, 60), -- việc của mình và bảng giao việc
	-- Việc của người khác. Tránh vàng (việc của mình) và trắng (viền của Interaction)
	OtherColors = {
		Color3.fromRGB(255, 182, 203), -- hồng nhạt
	},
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
local otherSlots: { [string]: number } = {} -- mã việc người khác đang cầm → chỉ số trong LOOK.OtherColors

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

-- Màu của từng việc người khác đang cầm. Màu ưu tiên theo Order của việc để các máy thường thấy cùng một màu;
-- màu đó đang có việc khác dùng thì lấy màu trống kế tiếp. Đã có màu thì giữ tới khi việc xong hoặc bị trả.
local function otherColors(tasks: Instance?, mine: string): { [string]: Color3 }
	local rows: { { id: string, order: number } } = {}
	local taken: { [string]: true } = {}
	for _, row in (if tasks then tasks:GetChildren() else {}) do
		local ownerId = row:GetAttribute("OwnerId")
		if row.Name ~= mine and typeof(ownerId) == "number" and ownerId ~= player.UserId
			and row:GetAttribute("Done") ~= true then
			local order = row:GetAttribute("Order")
			taken[row.Name] = true
			table.insert(rows, { id = row.Name, order = if typeof(order) == "number" then order else 1 })
		end
	end
	table.sort(rows, function(a, b)
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.id < b.id
	end)

	local used: { [number]: true } = {}
	for id, slot in otherSlots do
		if taken[id] then
			used[slot] = true
		else
			otherSlots[id] = nil
		end
	end

	local count = #LOOK.OtherColors
	local colors: { [string]: Color3 } = {}
	for _, row in rows do
		local slot = otherSlots[row.id]
		if slot == nil then
			slot = (row.order - 1) % count + 1
			for _ = 1, count do
				if not used[slot] then
					break
				end
				slot = slot % count + 1
			end
			used[slot] = true
			otherSlots[row.id] = slot
		end
		colors[row.id] = LOOK.OtherColors[slot]
	end
	return colors
end

local function refresh()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local origin = if root then root.Position else workspace.CurrentCamera.CFrame.Position

	-- Viền node thuộc việc mình đang cầm (Player.ActiveTask do TaskClaim ghi; "" là chưa nhận) và việc người khác đang cầm
	local active = player:GetAttribute("ActiveTask")
	local mine = if typeof(active) == "string" then active else ""

	local state = ReplicatedStorage:FindFirstChild("NightState")
	local tasks = state and state:FindFirstChild("Tasks")
	local others = otherColors(tasks, mine)
	local teammateRange = Config.TaskHighlight.SeeThroughRange * Config.TaskHighlight.TeammateScale

	local list: { { node: Instance, distance: number, own: boolean, color: Color3 } } = {}
	for node in nodes do
		local id = node:GetAttribute("TaskId")
		if typeof(id) ~= "string" or id == "" then
			continue
		end
		local own = id == mine
		local color = if own then LOOK.Color else others[id]
		local position = positionOf(node)
		if color and position and node:IsDescendantOf(workspace) then
			local distance = (position - origin).Magnitude
			if own or distance <= teammateRange then
				table.insert(list, { node = node, distance = distance, own = own, color = color })
			end
		end
	end
	-- Việc của mình trước, để việc người khác không chiếm hết Highlight; rồi tới gần trước xa sau
	table.sort(list, function(a, b)
		if a.own ~= b.own then
			return a.own
		end
		return a.distance < b.distance
	end)

	-- Nhiều node có thể chung một vật: mỗi vật chỉ một Highlight
	local adornees: { Instance } = {}
	local colorOf: { [Instance]: Color3 } = {} -- không có thì là LOOK.Color (bảng giao việc)
	local seeThrough: { [Instance]: true } = {} -- vật được viền xuyên tường
	local seen: { [Instance]: true } = {}
	-- Bảng giao việc có viền (trừ lúc bị tắt tương tác, hoặc mình đang cầm việc chưa xong: viền vàng lúc đó chỉ
	-- dành cho chỗ cần làm), đặt trước để không bị node khác chiếm chỗ
	local busy = false
	if mine ~= "" then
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
			colorOf[visual] = entry.color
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
		local color = (adornee and colorOf[adornee]) or LOOK.Color
		if highlight.OutlineColor ~= color then
			highlight.OutlineColor = color
		end
		local depth = if adornee and seeThrough[adornee] then Enum.HighlightDepthMode.AlwaysOnTop else LOOK.DepthMode
		if highlight.DepthMode ~= depth then
			highlight.DepthMode = depth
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
