--!strict
-- Bóng ma ngẫu nhiên phía client (K5, 28/12). Config.Sighting. Server SightingService gửi Fx "Sighting", cảnh, chỗ đứng
-- (CFrame, mặt ma nhìn về LookVector), tham số thêm. Chỉ máy người đó thấy. Bị dí, gục hoặc bắt đầu làm task thì ma mất ngay.
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local SightingFx = {}

local C = Config.Sighting
local WHISPER = "Mot_ThiTham"
local SEE_THROUGH = 0.3 -- part trong hơn mức này (kính) không chắn tầm nhìn
local MAX_PASS = 8

type Ghost = { model: Model, hide: (fade: number?) -> () }

local player = Players.LocalPlayer
local controllers: { [string]: any } = {}

local function flat(v: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-3 then f.Unit else Vector3.zAxis
end

local function eye(): CFrame
	return workspace.CurrentCamera.CFrame
end

-- Cảnh phải dừng ngay: bị dí, không còn Alive, đang làm task, tới giờ điểm danh (ai trượt sẽ bị hù phạt)
local function stopped(): boolean
	local chased = player:GetAttribute("ChasedBy")
	local busy = player:GetAttribute("InteractId")
	local nightState = ReplicatedStorage:FindFirstChild("NightState")
	return player:GetAttribute("State") ~= "Alive"
		or (type(chased) == "string" and chased ~= "")
		or (type(busy) == "string" and busy ~= "")
		or (nightState ~= nil and nightState:GetAttribute("RollCallBy") ~= nil)
end

local function rayParams(ignore: Instance?): RaycastParams
	local list: { Instance } = {}
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(list, other.Character)
		end
	end
	if ignore then
		table.insert(list, ignore)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = list
	return params
end

-- ignore: con ma đang xét. Humanoid tự bật lại CanCollide cho thân nên tia vẫn trúng nó dù CanQuery tắt
local function sees(point: Vector3, ignore: Instance?): boolean
	local from = eye().Position
	local params = rayParams(ignore)
	for _ = 1, MAX_PASS do
		local hit = workspace:Raycast(from, point - from, params)
		if hit == nil then
			return true
		end
		if hit.Instance:IsA("Terrain") or hit.Instance.Transparency < SEE_THROUGH then
			return false
		end
		params:AddToFilter(hit.Instance)
	end
	return false
end

-- Góc giữa hướng nhìn và ma (độ, theo mặt ngang)
local function angleTo(feet: Vector3): number
	local cf = eye()
	return math.deg(math.acos(math.clamp(flat(cf.LookVector):Dot(flat(feet - cf.Position)), -1, 1)))
end

local function looking(feet: Vector3, ghost: Ghost): boolean
	return angleTo(feet) <= C.SeeDegrees and sees(feet + Vector3.new(0, 5, 0), ghost.model)
end

local function distanceTo(feet: Vector3): number
	local offset = feet - eye().Position
	return Vector3.new(offset.X, 0, offset.Z).Magnitude
end

local function playAt(id: string, at: Vector3)
	controllers.Audio.PlayAt(id, at + Vector3.new(0, 4, 0))
end

-- Chờ `point` vào khung hình rồi mới cho ma hiện. false: SeenWaitSeconds rồi mà không nhìn tới, hoặc cảnh phải dừng
local function waitInView(point: Vector3, clear: boolean): boolean
	local began = os.clock()
	while not stopped() and os.clock() - began < C.SeenWaitSeconds do
		if controllers.ScareFx.InView(point, clear) then
			return true
		end
		RunService.Heartbeat:Wait()
	end
	return false
end

-- Ma đứng yên: nhìn đủ seeSeconds, lại gần nearRange, hoặc hết maxSeconds thì tan
local function stand(feet: Vector3, c: any)
	if not waitInView(feet + Vector3.new(0, 5, 0), not c.AngleOnly) then
		return
	end
	local ghost: Ghost? = controllers.ScareFx.Ghost(feet)
	if ghost == nil then
		return
	end
	local started = os.clock()
	local seen = 0
	while os.clock() - started < c.MaxSeconds and seen < c.SeeSeconds and distanceTo(feet) > c.NearRange do
		local dt = RunService.Heartbeat:Wait()
		if stopped() then
			ghost.hide(0)
			return
		end
		-- Window: khối va chạm của khung cửa sổ phủ kín ô kính nên chỉ xét góc nhìn (server đã xét tường)
		if looking(feet, ghost) or (c.AngleOnly and angleTo(feet) <= C.SeeDegrees) then
			if seen == 0 and c.Whisper then
				playAt(WHISPER, feet)
			end
			seen += dt
		end
	end
	ghost.hide(c.FadeSeconds)
end

local function far(at: CFrame)
	stand(at.Position, C.Far)
end

local function window(at: CFrame)
	stand(at.Position, C.Window)
end

local function cross(at: CFrame, to: any)
	if typeof(to) ~= "Vector3" then
		return
	end
	local c = C.Cross
	local from = at.Position
	-- lướt chưa tới 1 giây: chờ khung cửa vào khung hình rồi mới chạy
	if not waitInView((from + to) / 2 + Vector3.new(0, 4, 0), true) then
		return
	end
	local ghost: Ghost? = controllers.ScareFx.Ghost(from, at)
	if ghost == nil then
		return
	end
	playAt(WHISPER, (from + to) / 2)
	local start = ghost.model:GetPivot()
	local seconds = (to - from).Magnitude / c.Speed
	local began = os.clock()
	while os.clock() - began < seconds and not stopped() do
		RunService.Heartbeat:Wait()
		ghost.model:PivotTo(start + (to - from) * math.min((os.clock() - began) / seconds, 1))
	end
	ghost.hide(0)
end

-- Approach --------------------------------------------------------------------

local BODY = Vector3.new(2.4, 4, 2.4) -- thân ma khi dò vật cản, bỏ 1,5 stud sát đất (bậc thềm, vỉa hè)
local WAIST = Vector3.new(0, 3.5, 0)
local MAX_RISE = 4 -- stud: lên xuống tối đa mỗi bước khi bám mặt đất
local SAME_FLOOR = 5

-- Mặt đất dưới `pos` (bám theo dốc, bậc thang)
local function groundAt(pos: Vector3, ignore: Instance?): Vector3?
	local params = rayParams(ignore)
	params.RespectCanCollide = true
	local hit = workspace:Raycast(pos + Vector3.new(0, MAX_RISE, 0), Vector3.new(0, -MAX_RISE * 2, 0), params)
	return if hit and hit.Normal.Y >= 0.6 then hit.Position else nil
end

-- Thân ma đi thẳng từ from tới to không vướng gì
local function clearLine(from: Vector3, to: Vector3, ignore: Instance): boolean
	local params = rayParams(ignore)
	params.RespectCanCollide = true
	local offset = to - from
	return math.abs(offset.Y) < 1.5 and workspace:Blockcast(CFrame.new(from + WAIST), BODY, offset, params) == nil
end

-- Có phần nào của ma nằm trong màn hình (thêm một chút ngoài mép) mà không bị che
local function watched(feet: Vector3, ghost: Ghost): boolean
	local camera = workspace.CurrentCamera
	local size = camera.ViewportSize
	local margin = size.X * C.Approach.ScreenMargin
	for _, height in { 5.5, 3.5, 1 } do
		local point = feet + Vector3.new(0, height, 0)
		local at = camera:WorldToViewportPoint(point)
		if at.Z > 0 and at.X > -margin and at.X < size.X + margin and at.Y > -margin and at.Y < size.Y + margin
			and sees(point, ghost.model) then
			return true
		end
	end
	return false
end

-- Quái thật đang ở gần: không ép camera, không jumpscare (người chơi có thể bị bắt vì mất điều khiển)
local function monsterNear(): boolean
	for _, part in workspace:GetPartBoundsInRadius(eye().Position, Config.Scare.QuietMonsterDistance) do
		local model = part:FindFirstAncestorWhichIsA("Model")
		while model do
			if model:GetAttribute("AIState") ~= nil then
				return true
			end
			model = model:FindFirstAncestorWhichIsA("Model")
		end
	end
	return false
end

-- Ma lao từ chỗ nó đứng. Đang ở ngoài khung hình thì camera quay về phía nó trước
local function lunge(feet: Vector3, seen: boolean)
	local cam = eye().Position
	controllers.ScareFx.Play("Door", CFrame.lookAt(feet, Vector3.new(cam.X, feet.Y, cam.Z)), nil, if seen then nil else "Turn")
end

local function approach(at: CFrame)
	local c = C.Approach
	local feet = at.Position
	if not waitInView(feet + Vector3.new(0, 5, 0), true) then
		return
	end
	local ghost: Ghost? = controllers.ScareFx.Ghost(feet)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if ghost == nil then
		return
	elseif root == nil or not root:IsA("BasePart") then
		ghost.hide(0)
		return
	end
	local model = ghost.model
	local function facing(): CFrame
		return CFrame.lookAt(feet, feet + flat(root.Position - feet))
	end
	local offset = facing():ToObjectSpace(model:GetPivot())
	local speed = Config.Stamina.RunSpeed + c.SpeedOverRun
	local path = PathfindingService:CreatePath({ AgentRadius = 1.5, AgentHeight = 6, AgentCanJump = false, AgentCanClimb = false })
	local points: { Vector3 } = {}
	local nextPoint = 1
	local computing = false
	local lastCompute = -math.huge

	local function repath(target: Vector3)
		if computing or os.clock() - lastCompute < c.RepathSeconds then
			return
		end
		computing = true
		lastCompute = os.clock()
		task.spawn(function()
			local ok = pcall(function()
				path:ComputeAsync(feet, target)
			end)
			points = {}
			if ok and path.Status == Enum.PathStatus.Success then
				for _, waypoint in path:GetWaypoints() do
					table.insert(points, waypoint.Position)
				end
			end
			nextPoint = 2 -- điểm đầu là chỗ đang đứng
			computing = false
		end)
	end

	-- Tiến một bước về phía người chơi: đi thẳng nếu trống, không thì theo đường vòng. Không có đường thì đứng yên
	local function advance(step: number)
		local target = groundAt(root.Position - Vector3.new(0, 3, 0), model)
		if target == nil then
			return
		end
		local goal: Vector3? = nil
		if clearLine(feet, target, model) then
			goal = target
			points = {}
		else
			repath(target)
			while points[nextPoint] and (points[nextPoint] - feet).Magnitude < 1 do
				nextPoint += 1
			end
			goal = points[nextPoint]
		end
		if goal == nil then
			return
		end
		local flatGoal = Vector3.new(goal.X, feet.Y, goal.Z)
		local distance = (flatGoal - feet).Magnitude
		if distance < 1e-3 then
			nextPoint += 1
			return
		end
		local ground = groundAt(feet + (flatGoal - feet).Unit * math.min(step, distance), model)
		if ground then
			feet = ground
			model:PivotTo(facing() * offset)
		end
	end

	local deadline = os.clock() + c.MaxSeconds
	while true do
		local dt = RunService.Heartbeat:Wait()
		if stopped() or root.Parent == nil or player:GetAttribute("InSafeZone") == true then
			ghost.hide(0)
			return
		end
		local seen = watched(feet, ghost)
		if os.clock() > deadline then
			ghost.hide(if seen then c.FadeSeconds else 0)
			return
		end
		local near = distanceTo(feet) <= c.ReachRange and math.abs(root.Position.Y - 3 - feet.Y) < SAME_FLOOR
			and sees(feet + Vector3.new(0, 5, 0), model)
		if near then
			ghost.hide(0)
			if not monsterNear() then
				lunge(feet, seen)
			end
			return
		elseif not seen then
			advance(speed * dt)
		end
	end
end

local SCENES: { [string]: (at: CFrame, extra: any) -> () } = {
	Far = far :: any,
	Window = window :: any,
	Cross = cross,
	Approach = approach :: any,
}

function SightingFx.Init(c: { [string]: any })
	controllers = c
end

function SightingFx.Start()
	Net.OnClient("Fx", function(kind: any, scene: any, at: any, extra: any)
		local play = if kind == "Sighting" then SCENES[scene] else nil
		if play and typeof(at) == "CFrame" then
			task.spawn(play, at, extra)
		end
	end)
end

return SightingFx
