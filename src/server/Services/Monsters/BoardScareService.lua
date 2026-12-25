--!strict
-- Chữ "LIGHTS OFF" trên bảng phấn (K5, Sinh 25/12). Config.BoardScare.
--   Xoá xong một bảng của task "Tidy the classroom" (TaskNode MauTask = DonLop, Kieu = MG3) ở đêm có trong Nights:
--   đèn phòng đó nhấp nháy liên tục, rồi trên bảng tự hiện chữ nguệch ngoạc. Chữ ở lại tới hết đêm.
--   Đèn thôi nhấp nháy khi công tắc của phòng (TaskNode DonLop cùng Building và Phong, bước tắt đèn) được làm xong;
--   phòng không có công tắc, hoặc đã tắt đèn trước khi xoá bảng, thì nhấp nháy NoSwitchSeconds giây.
-- Chỉ đổi hình ảnh: không trừ sanity, không đổi vùng sáng logic, không cản task.
-- Server chỉ đặt một Part vô hình tag BoardScrawl áp mặt bảng (WriteAt = giờ server bắt đầu viết);
-- client Monsters/BoardScrawlFx vẽ nét chữ.
-- Lệnh debug: /debug die → chạy cảnh ở bảng gần nhất | /debug die off → xoá chữ, dừng đèn
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local BoardScareService = {}

local NODE_TAG = "TaskNode"
local SCRAWL_TAG = "BoardScrawl"
local TEMPLATE = "DonLop"
local WIPE_KIND = "MG3"
local LAMP_TAGS = { "PowerGrid", "FlickerLight" }
local LAMP_RADIUS = 1.5 -- stud: Flicker quanh tâm đèn, chỉ trúng đúng đèn đó
local PULSE_SECONDS = 0.6 -- mỗi nhịp gia hạn chập chờn
local PROBE_DISTANCE = 40 -- stud: dò xem phía nào của bảng là lòng phòng

type Face = { cframe: CFrame, width: number, height: number } -- cframe nhìn ra lòng phòng, nằm sát mặt bảng
type Axis = { dir: Vector3, size: number }
type Scene = { scrawl: Part, active: boolean }

local services: { [string]: any } = {}
local scenes: { [Instance]: Scene } = {}

local function isBoardNode(node: Instance): boolean
	return node:GetAttribute("MauTask") == TEMPLATE
		and node:GetAttribute("Kieu") == WIPE_KIND
		and node:IsDescendantOf(workspace)
end

-- Khối lớn nhất của bảng (map trỏ bảng qua ObjectValue Vat trên node)
local function boardPart(node: Instance): BasePart?
	local link = node:FindFirstChild("Vat")
	local board = if link and link:IsA("ObjectValue") then link.Value else nil
	if board == nil then
		return nil
	end
	local list = board:GetDescendants()
	table.insert(list, board)
	local best: BasePart? = nil
	local bestVolume = 0
	for _, d in list do
		if d:IsA("BasePart") then
			local volume = d.Size.X * d.Size.Y * d.Size.Z
			if volume > bestVolume then
				best, bestVolume = d, volume
			end
		end
	end
	return best
end

local function clearDistance(from: Vector3, direction: Vector3, params: RaycastParams): number
	local hit = workspace:Raycast(from, direction * PROBE_DISTANCE, params)
	return if hit then hit.Distance else PROBE_DISTANCE
end

-- Mặt bảng quay ra lòng phòng: trục mỏng nhất là pháp tuyến, phía nào thoáng hơn là lòng phòng
local function faceOf(part: BasePart): Face?
	local cf, size = part.CFrame, part.Size
	local axes: { Axis } = {
		{ dir = cf.RightVector, size = size.X },
		{ dir = cf.UpVector, size = size.Y },
		{ dir = cf.LookVector, size = size.Z },
	}
	table.sort(axes, function(a: Axis, b: Axis): boolean
		return a.size < b.size
	end)
	local normal, thickness = axes[1].dir, axes[1].size
	if math.abs(normal.Y) > 0.5 then
		return nil -- bảng nằm ngang
	end
	local upright = math.abs(axes[2].dir.Y) > math.abs(axes[3].dir.Y)
	local height = if upright then axes[2].size else axes[3].size
	local width = if upright then axes[3].size else axes[2].size

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { part.Parent or part }
	for _, p in services.NightDirector.Players() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	if clearDistance(cf.Position, -normal, params) > clearDistance(cf.Position, normal, params) then
		normal = -normal
	end
	local at = cf.Position + normal * (thickness / 2 + Config.BoardScare.SurfaceGap)
	return { cframe = CFrame.lookAt(at, at + normal), width = width, height = height }
end

-- Tâm các đèn của phòng: trước mặt bảng, cùng tầng, không lệch sang hành lang hay phòng bên
local function roomLamps(face: Face): { Vector3 }
	local c = Config.BoardScare
	local found: { Vector3 } = {}
	for _, tag in LAMP_TAGS do
		for _, lamp in CollectionService:GetTagged(tag) do
			if not lamp:IsDescendantOf(workspace) then
				continue
			end
			local pos = if lamp:IsA("Model") then lamp:GetPivot().Position
				elseif lamp:IsA("BasePart") then lamp.Position
				else nil
			if pos == nil or table.find(found, pos) then
				continue
			end
			local offset = face.cframe:PointToObjectSpace(pos)
			if offset.Z < 0 and -offset.Z <= c.RoomDepth and math.abs(offset.X) <= c.RoomHalfWidth
				and offset.Y > 0 and offset.Y <= c.RoomHeight then
				table.insert(found, pos)
			end
		end
	end
	return found
end

-- Công tắc đèn của phòng có bảng này, được bốc trong đêm
local function switchOf(board: Instance): Instance?
	local room = board:GetAttribute("Phong")
	if room == nil then
		return nil
	end
	for _, node in CollectionService:GetTagged(NODE_TAG) do
		if node:GetAttribute("MauTask") == TEMPLATE
			and node:GetAttribute("Step") == Config.BoardScare.SwitchStep
			and node:GetAttribute("Building") == board:GetAttribute("Building")
			and node:GetAttribute("Phong") == room
			and node:GetAttribute("Active") == true
			and node:IsDescendantOf(workspace) then
			return node
		end
	end
	return nil
end

local function isDone(node: Instance?): boolean
	return node ~= nil and node:GetAttribute("Done") == true
end

local function stop(node: Instance)
	local scene = scenes[node]
	if scene then
		scenes[node] = nil
		scene.active = false
		scene.scrawl:Destroy()
	end
end

local function play(node: Instance)
	local c = Config.BoardScare
	local part = boardPart(node)
	local face = part and faceOf(part)
	if face == nil then
		warn(`[BoardScareService] {node:GetFullName()}: không tìm được mặt bảng (ObjectValue Vat)`)
		return
	end
	stop(node)

	local scrawl = Instance.new("Part")
	scrawl.Name = "BoardScrawl"
	scrawl.Anchored = true
	scrawl.CanCollide = false
	scrawl.CanQuery = false
	scrawl.CanTouch = false
	scrawl.CastShadow = false
	scrawl.Transparency = 1
	scrawl.Size = Vector3.new(face.width * c.FillWidth, face.height * c.FillHeight, 0.05)
	scrawl.CFrame = face.cframe
	scrawl:SetAttribute("WriteAt", workspace:GetServerTimeNow() + c.WriteDelaySeconds)
	CollectionService:AddTag(scrawl, SCRAWL_TAG)
	scrawl.Parent = workspace

	local scene: Scene = { scrawl = scrawl, active = true }
	scenes[node] = scene

	local lamps = roomLamps(face)
	local switch = switchOf(node)
	local waitForSwitch = switch ~= nil and not isDone(switch)
	local untilTime = os.clock() + c.NoSwitchSeconds
	task.spawn(function()
		while scene.active do
			if waitForSwitch then
				if isDone(switch) then
					break
				end
			elseif os.clock() >= untilTime then
				break
			end
			for _, pos in lamps do
				services.LightingService.Flicker(pos, LAMP_RADIUS, PULSE_SECONDS)
			end
			task.wait(PULSE_SECONDS / 2)
		end
	end)
	print(`[BoardScareService] {node:GetAttribute("NodeId")}: {#lamps} đèn nhấp nháy`)
end

local function onDone(node: Instance)
	if node:GetAttribute("Done") ~= true then
		return
	end
	if Config.BoardScare.Enabled and Config.BoardScare.Nights[services.NightDirector.Night()] and scenes[node] == nil then
		play(node)
	end
end

local function debugCommand(p: Player, action: string?)
	if action == "off" then
		for node in table.clone(scenes) do
			stop(node)
		end
		return
	end
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local best: BasePart? = nil
	local bestDistance = math.huge
	for _, node in CollectionService:GetTagged(NODE_TAG) do
		if node:IsA("BasePart") and isBoardNode(node) then
			local distance = (node.Position - root.Position).Magnitude
			if distance < bestDistance then
				best, bestDistance = node, distance
			end
		end
	end
	if best == nil then
		error("Map không có bảng nào của task DonLop")
	end
	play(best)
	print(`[Debug] Bảng {best.Name} cách {math.round(bestDistance)} stud`)
end

function BoardScareService.Init(s: { [string]: any })
	services = s
end

function BoardScareService.Start()
	for _, node in CollectionService:GetTagged(NODE_TAG) do
		if isBoardNode(node) then
			node:GetAttributeChangedSignal("Done"):Connect(function()
				onDone(node)
			end)
		end
	end
	services.DebugService.Register("die", debugCommand)
end

return BoardScareService
