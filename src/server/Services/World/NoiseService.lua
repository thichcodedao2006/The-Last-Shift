--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service sử dụng kiểm soát âm thanh chung (tất cả người chơi đều nghe, giữa quái với nhau, ...)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Config = require(ReplicatedStorage.Shared.Config)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local NoiseService = {}
NoiseService.Heard = Signal.new() :: Signal.Signal<Vector3, number, string>

local services: { [string]: any } = {}
local levelUntil: { [Player]: number } = {} -- thời điểm NoiseLevel hết hiệu lực

-- Trả về NoiseLevel tương ứng với bán kính Noise
local function toLevel(radius: number): number
	local level = 0
	for i, threshold in Config.Noise.LevelThresholds do
		if radius >= threshold then
			level = i
		end
	end
	return level
end

-- Điều chỉnh NoiseLevel theo bán kính Noise
local function setLevel(p: Player, level: number)
	local current = (p:GetAttribute("NoiseLevel") :: number?) or 0
	if level < current and os.clock() < (levelUntil[p] or 0) then
		return -- đang có mức cao hơn chưa hết hạn
	end
	p:SetAttribute("NoiseLevel", level)
	local untilTime = os.clock() + Config.Noise.LevelDecaySeconds
	levelUntil[p] = untilTime
	task.delay(Config.Noise.LevelDecaySeconds, function()
		if levelUntil[p] == untilTime and p.Parent then
			p:SetAttribute("NoiseLevel", 0)
		end
	end)
end

-- Số đồng đội còn sống đứng gần nguồn ồn (không tính người phát)
local function nearbyAllies(pos: Vector3, emitter: Player): number
	local count = 0
	for _, p in Players:GetPlayers() do
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if p ~= emitter and root and services.PlayerState.Get(p) == "Alive"
			and (root.Position - pos).Magnitude <= Config.Noise.GroupRadius then
			count += 1
		end
	end
	return count
end

function NoiseService.Init(s: { [string]: any })
	services = s -- chỉ lưu tham chiếu, không gọi gì (quy ước 2)
end

function NoiseService.Start()
	Players.PlayerRemoving:Connect(function(p)
		levelUntil[p] = nil
	end)
end

function NoiseService.Emit(pos: Vector3, radius: number, source: string, emitter: Player?)
	if emitter then
		if source == "run" then
			radius *= services.RoleService.Stat(emitter, "RunNoise")
		end
		radius *= 1 + (Config.Noise.GroupMultiplier - 1) * nearbyAllies(pos, emitter)
		setLevel(emitter, toLevel(radius))
	end

	if radius <= 0 then
		return
	end

	services.DebugDraw.Sphere("Noise", pos, radius, Color3.new(1, 0.6, 0), 1)
	NoiseService.Heard:Fire(pos, radius, source)
end

return NoiseService