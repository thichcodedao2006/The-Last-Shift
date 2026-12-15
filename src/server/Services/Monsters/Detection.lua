--!strict
-- Services/Monsters/Detection (cụm K5 Quái vật)
-- Một hàm duy nhất cho mọi nguồn làm quái phát hiện người chơi dễ hơn (Roadmap 4.2).
-- Tạm cộng dồn các nguồn (chờ Design chốt câu hỏi 1), có trần Config.Monster.DetectionCap:
--   (1 + khóa 5h (×phút) + sanity 1–29 + khu cúp điện tới sáng + nhóm đông + về khuya) × Guard Đêm 1
-- Guard Đêm 1 nhân cả tổng (Night1Sensitivity) rồi mới chặn trần (D2.2).
-- Ví dụ: khóa 3 phút (+0,6) và sanity 25 (+0,25) ra ×1,85; Guard Đêm 1 ×2 thì 3,7, chặn trần còn 2.
-- Chưa tính: Báo động và còi Đêm 3 (là chế độ săn của MonsterAI, không phải hệ số),
-- Master Takudo chạy êm (đã giảm bán kính tiếng chạy ở NoiseService).
-- Lệnh debug: /debug detect [tên người chơi]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Detection = {}

export type Source = { name: string, bonus: number }

local services: { [string]: any } = {}
local nightState: Instance? = nil

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function nightAttribute(name: string): any
	return nightState and nightState:GetAttribute(name)
end

-- Số đồng đội còn sống đứng gần người này
local function nearbyAllies(p: Player, pos: Vector3): number
	local count = 0
	for _, other in Players:GetPlayers() do
		local root = rootOf(other)
		if other ~= p and root and services.PlayerState.Get(other) == "Alive"
			and (root.Position - pos).Magnitude <= Config.Monster.GroupRadius then
			count += 1
		end
	end
	return count
end

-- Từng nguồn đang có hiệu lực và tổng (đã áp trần). monster có thể nil khi chỉ xem theo người chơi.
function Detection.Breakdown(monster: Model?, p: Player): ({ Source }, number)
	local m = Config.Monster
	local sources: { Source } = {}
	local function add(name: string, bonus: number)
		if bonus ~= 0 then
			table.insert(sources, { name = name, bonus = bonus })
		end
	end

	add("Khóa 5h", services.NightClock.LockedMinutes() * m.LockedPerMinuteBonus)

	local sanity = p:GetAttribute("Sanity")
	if typeof(sanity) == "number" and sanity >= Config.Sanity.Tiers.Low and sanity < Config.Sanity.Tiers.Mid then
		add("Sanity 1–29", Config.Sanity.LowTierDetectionBonus)
	end

	local root = rootOf(p)
	-- Khu cúp điện tới sáng: DarkZone (một khu), hoặc PowerDead (sự kiện cúp điện quá hạn, EventDirector) mà khu
	-- người chơi đang đứng vẫn mất điện
	local darkZone = nightAttribute("DarkZone")
	local zone = if root then services.WorldService.ZoneOf(root.Position) else 0
	if root and ((typeof(darkZone) == "number" and darkZone ~= 0 and zone == darkZone)
		or (nightAttribute("PowerDead") == true and zone ~= 0 and not services.LightingService.IsPowered(zone))) then
		add("Khu cúp điện", m.DarkZoneBonus)
	end

	if root and m.GroupBonus ~= 0 then
		add("Nhóm đông", m.GroupBonus * nearbyAllies(p, root.Position))
	end

	local clock = nightAttribute("Clock")
	if typeof(clock) == "number" and clock >= m.LateNightFromMinute then
		add("Về khuya", m.LateNightBonus)
	end

	local total = 1
	for _, source in sources do
		total += source.bonus
	end
	-- Guard Đêm 1: nhân cả tổng, ghi phần tăng thêm thành một nguồn để /debug detect thấy
	if monster and monster:GetAttribute("Kind") == "Guard" and nightAttribute("Night") == 1 then
		local extra = total * (m.Night1Sensitivity - 1)
		add(`Guard Đêm 1 ×{m.Night1Sensitivity}`, extra)
		total += extra
	end
	-- Trần theo loại quái: Config.<Kind>.DetectionCap (Guard rút ngắn thời gian nhìn nên trần cao hơn) hoặc chung
	local own = if monster then (Config :: any)[monster:GetAttribute("Kind") or ""] else nil
	local cap = if type(own) == "table" and own.DetectionCap then own.DetectionCap else m.DetectionCap
	return sources, math.clamp(total, 0, cap)
end

-- 1 là bình thường; lớn hơn là dễ bị phát hiện hơn. Không vượt Config.Monster.DetectionCap
function Detection.Multiplier(monster: Model, p: Player): number
	local _, total = Detection.Breakdown(monster, p)
	return total
end

-- /debug detect [tên]: in bảng hệ số của từng người (hoặc một người) với từng quái đang có
local function detectCommand(_p: Player, name: string?)
	local monsters: { Model? } = services.MonsterAI.All()
	if #monsters == 0 then
		monsters = { nil } -- chưa có quái: vẫn xem các nguồn theo người chơi
	end
	for _, p in Players:GetPlayers() do
		if name == nil or string.lower(p.Name):find(string.lower(name), 1, true) then
			for i = 1, math.max(#monsters, 1) do
				local monster = monsters[i]
				local sources, total = Detection.Breakdown(monster, p)
				local parts = {}
				for _, source in sources do
					table.insert(parts, `{source.name} +{string.format("%.2f", source.bonus)}`)
				end
				local detail = if #parts > 0 then table.concat(parts, ", ") else "không có nguồn nào"
				print(
					`[Debug] Detection {p.Name} · {if monster then monster.Name else "(chưa có quái)"}: `
						.. `×{string.format("%.2f", total)} (trần {Config.Monster.DetectionCap}) · {detail}`
				)
			end
		end
	end
end

function Detection.Init(s: { [string]: any })
	services = s
end

function Detection.Start()
	nightState = ReplicatedStorage:WaitForChild("NightState", 10)
	services.DebugService.Register("detect", detectCommand)
end

return Detection
