--!strict
-- Services/Night/TaskClaim (cụm K4 Luật của đêm) · BẢN DEMO nhận việc ở bảng giao ca
-- Luật: mỗi người chỉ cầm một việc; việc đang cầm chưa xong thì không nhận được việc khác.
--   - Giữ E vào bảng giao ca (Part có tag "TaskBoard" ở nhà bảo vệ 41) → server bảo client mở UI bảng giao ca
--     (Remote OpenTaskBoard, client Presentation/TaskBoardUI). Bảng liệt kê mọi việc trong NightState.Tasks.
--   - Bấm một việc còn trống → client gửi ClaimTask(mã). Server kiểm: đứng gần bảng, đang rảnh, việc còn trống,
--     chưa xong. Hợp lệ thì ghi:
--       Player.ActiveTask = mã task ("" là chưa nhận) → sổ giao ca (Presentation/Notebook) hiện đúng việc
--       NightState.Tasks/<mã>.Owner = tên hiển thị, .OwnerId = UserId → bảng hiện "đã nhận: <tên>" cho mọi người
--   - Việc xong (Done) thì giữ Owner để bảng ghi "đã xong", người đó được nhận việc mới.
--   - Người rời trận khi việc chưa xong thì trả việc (xoá Owner). Đêm mới dựng lại NightState.Tasks thì mọi người
--     về "chưa nhận việc".
-- CHƯA CHẶN người khác làm node của việc mình cầm: muốn chặn thì TaskService hỏi TaskClaim.Owner(taskId) trong
-- CanUse của node. Bản demo để thử luồng nhận việc, bảng giao ca và sổ giao ca.
--
-- Lệnh debug (Studio): /debug viec              in ai đang cầm việc gì
--                      /debug viec nhan [mã]    nhận việc (không ghi mã thì lấy việc trống đầu tiên)
--                      /debug viec bo           bỏ việc đang cầm
--                      /debug viec bang         mở UI bảng giao ca mà không cần tới bảng
--   Đẩy tiến độ việc đang cầm: /debug task step <mã>  ·  xong cả việc: /debug task done <mã>
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local TaskClaim = {}

local BOARD_TAG = "TaskBoard"
local ATTRIBUTE = "ActiveTask"
local HOLD_SECONDS = 0.5 -- tạm: giữ E bấy nhiêu giây để mở bảng
local BOARD_RANGE = 10 -- tạm: bảng to, đứng xa hơn tầm mặc định
local CLAIM_RANGE = 16 -- chọn việc khi UI đang mở: cho xê dịch một chút so với lúc mở bảng


local Services: { [string]: any } = {}
local claims: { [string]: Player } = {} -- mã task → người đang cầm (việc chưa xong)
local boardOpenUntil: { [Player]: number } = {} -- /debug viec bang: cho chọn việc dù đứng xa bảng

-- Bảng chỉ mở khi đã vào ca: Phase = "Night" và hết đếm ngược đầu ca (StartAt = nil).
-- Lúc chờ người, đếm ngược, hay từ 6h trở đi thì bảng tắt: không hiện "E", server không nhận việc.
local function boardsOpen(): boolean
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	return nightState ~= nil
		and nightState:GetAttribute("Phase") == "Night"
		and nightState:GetAttribute("StartAt") == nil
end

-- Bảng dùng ở đêm này không: Attribute Dem trên bảng ("1", "1,2"); không có Dem thì dùng mọi đêm (Config.Night).
-- Bảng nằm ngoài Workspace (bản sao lưu trong ServerStorage) thì bỏ qua
local function boardForNight(board: Instance): boolean
	if not board:IsDescendantOf(workspace) then
		return false
	end
	local dem = board:GetAttribute("Dem")
	if dem == nil then
		return true
	end
	local night = Services.NightDirector.Night()
	for x in tostring(dem):gmatch("%d+") do
		if tonumber(x) == night then
			return true
		end
	end
	return false
end

local function refreshBoards()
	local open = boardsOpen()
	for _, board in CollectionService:GetTagged(BOARD_TAG) do
		Services.InteractionService.SetEnabled(board, open and boardForNight(board))
	end
end

local function tasksFolder(): Instance?
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	return nightState and nightState:FindFirstChild("Tasks")
end

local function rowOf(id: string): Instance?
	local folder = tasksFolder()
	return if folder and id ~= "" then folder:FindFirstChild(id) else nil
end

local function activeOf(p: Player): string
	local id = p:GetAttribute(ATTRIBUTE)
	return if typeof(id) == "string" then id else ""
end

-- Đang cầm việc chưa xong thì không được nhận thêm
local function isBusy(p: Player): boolean
	local row = rowOf(activeOf(p))
	return row ~= nil and row:GetAttribute("Done") ~= true
end

local function setOwner(row: Instance, p: Player?)
	row:SetAttribute("Owner", if p then p.DisplayName else nil)
	row:SetAttribute("OwnerId", if p then p.UserId else nil)
end

-- Trả việc đang cầm (chưa xong) về trống
local function release(p: Player)
	for id, owner in claims do
		if owner == p then
			claims[id] = nil
			local row = rowOf(id)
			if row and row:GetAttribute("Done") ~= true then
				setOwner(row, nil)
			end
		end
	end
end

local function nearBoard(p: Player): boolean
	if (boardOpenUntil[p] or 0) > os.clock() then
		return true
	end
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return false
	end
	for _, board in CollectionService:GetTagged(BOARD_TAG) do
		if not boardForNight(board) then
			continue
		end
		local pos = if board:IsA("BasePart") then board.Position elseif board:IsA("Model") then board:GetPivot().Position else nil
		if pos and (pos - root.Position).Magnitude <= CLAIM_RANGE then
			return true
		end
	end
	return false
end

-- Nhận đúng việc người chơi chọn; trả về nil nếu được, hoặc lý do
local function claim(p: Player, id: string): string?
	local row = rowOf(id)
	if row == nil then
		return "không có việc này"
	end
	if row:GetAttribute("Done") == true then
		return "việc đã xong"
	end
	if row:GetAttribute("Locked") == true then
		return "việc đang khoá, chờ việc trước xong"
	end
	if isBusy(p) then
		return `đang cầm việc {activeOf(p)} chưa xong`
	end
	local owner = claims[id]
	if owner ~= nil and owner ~= p then
		return "việc đã có người nhận"
	end
	claims[id] = p
	setOwner(row, p)
	p:SetAttribute(ATTRIBUTE, id)
	print(`[TaskClaim] {p.Name} nhận việc {id}`)
	return nil
end

-- Việc trống đầu tiên theo Order (cho lệnh debug)
local function firstFree(): string?
	local folder = tasksFolder()
	if folder == nil then
		return nil
	end
	local best: Instance? = nil
	for _, row in folder:GetChildren() do
		if row:GetAttribute("Done") ~= true and claims[row.Name] == nil then
			local b = best
			if b == nil or ((row:GetAttribute("Order") or 0) :: number) < ((b:GetAttribute("Order") or 0) :: number) then
				best = row
			end
		end
	end
	return if best then best.Name else nil
end

-- Đêm mới: bảng task dựng lại, mọi người về chưa nhận việc
local function resetAll()
	table.clear(claims)
	for _, p in Players:GetPlayers() do
		p:SetAttribute(ATTRIBUTE, "")
	end
end

local function watchTasks(folder: Instance)
	folder.ChildRemoved:Connect(function(row)
		local owner = claims[row.Name]
		claims[row.Name] = nil
		if owner and activeOf(owner) == row.Name then
			owner:SetAttribute(ATTRIBUTE, "")
		end
	end)
	-- việc xong: thôi giữ chỗ (Owner vẫn ghi trên dòng để bảng hiện "đã xong")
	local function hook(row: Instance)
		row:GetAttributeChangedSignal("Done"):Connect(function()
			if row:GetAttribute("Done") == true then
				claims[row.Name] = nil
			end
		end)
	end
	for _, row in folder:GetChildren() do
		hook(row)
	end
	folder.ChildAdded:Connect(hook)
end

local function viecCommand(p: Player, action: string?, value: string?)
	if action == "nhan" then
		local id = value or firstFree()
		if id == nil then
			error("Không còn việc nào trống")
		end
		local reason = claim(p, id)
		if reason then
			error(`Không nhận được: {reason}`)
		end
	elseif action == "bo" then
		release(p)
		p:SetAttribute(ATTRIBUTE, "")
	elseif action == "bang" then
		boardOpenUntil[p] = os.clock() + 120
		Net.FireClient("OpenTaskBoard", p)
	elseif action ~= nil then
		error("Dùng: /debug viec [nhan <mã>|bo|bang]")
	end
	for _, player in Players:GetPlayers() do
		local id = activeOf(player)
		local row = rowOf(id)
		local state = if id == "" then "(chưa nhận)" elseif row == nil then `{id} (không còn)` elseif row:GetAttribute("Done") then `{id} (xong)` else id
		print(`[TaskClaim] {player.Name}: {state}`)
	end
end

function TaskClaim.Init(services: { [string]: any })
	Services = services
end

function TaskClaim.Start()
	for _, p in Players:GetPlayers() do
		p:SetAttribute(ATTRIBUTE, "")
	end
	Players.PlayerAdded:Connect(function(p)
		p:SetAttribute(ATTRIBUTE, "")
	end)
	Players.PlayerRemoving:Connect(function(p)
		release(p)
		boardOpenUntil[p] = nil
	end)

	refreshBoards() -- vào game là tắt bảng ngay (NightState chưa có cũng tính là chưa vào ca)
	CollectionService:GetInstanceAddedSignal(BOARD_TAG):Connect(function(board)
		Services.InteractionService.SetEnabled(board, boardsOpen() and boardForNight(board))
	end)

	Services.InteractionService.Register(BOARD_TAG, {
		HoldSeconds = HOLD_SECONDS,
		MaxDistance = BOARD_RANGE,
		Text = "Xem bảng giao ca",
		OnComplete = function(p: Player, _board: Instance)
			Net.FireClient("OpenTaskBoard", p)
		end,
	})

	Net.OnServer("ClaimTask", function(p: Player, id: string)
		if not boardsOpen() and (boardOpenUntil[p] or 0) <= os.clock() then
			return -- chưa vào ca (lệnh /debug viec bang vẫn dùng được để test)
		end
		if not nearBoard(p) then
			return -- đứng xa bảng: bỏ qua
		end
		local reason = claim(p, id)
		if reason then
			print(`[TaskClaim] {p.Name} không nhận được {id}: {reason}`)
		end
	end)

	Services.DebugService.Register("viec", viecCommand)

	task.spawn(function()
		local nightState = ReplicatedStorage:WaitForChild("NightState")
		refreshBoards()
		nightState:GetAttributeChangedSignal("Phase"):Connect(refreshBoards)
		nightState:GetAttributeChangedSignal("StartAt"):Connect(refreshBoards)
		local folder = nightState:FindFirstChild("Tasks")
		if folder then
			watchTasks(folder)
		end
		nightState.ChildAdded:Connect(function(child)
			if child.Name == "Tasks" then
				resetAll()
				watchTasks(child)
			end
		end)
	end)
end

-- Người đang cầm việc (để TaskService chặn người khác làm node của việc đó, khi nhóm muốn)
function TaskClaim.Owner(taskId: string): Player?
	return claims[taskId]
end

return TaskClaim
