--!strict
-- Luật nằm bò sau khi bị quái bắt:
--   - MonsterAI.Caught → PlayerState "Downed". Mọi đường vào Downed (kể cả /debug state Downed)
--     đều đi qua PlayerState.Changed nên cùng một luồng: ghi DownedUntil, gắn tag Revivable lên character.
--   - Lúc nằm (Tiến 29/12): mất ngay HitLossByNight[đêm] sanity (chừa lại ít nhất HitLeaves để còn kịp cứu),
--     rồi −1 mỗi DrainEverySeconds (tính từ thời gian đã nằm chứ không cộng dồn dt).
--     Sanity về 0 thì SanityService chuyển Dead; service này chỉ dọn dẹp.
--   - Hết DownedSecondsByPlayers[số người chưa chết] tự đứng dậy (how = "auto"); đồng đội giữ E 3 giây để cứu (how = "hold").
--     Cả hai đều được miễn nhiễm ImmuneSeconds (MonsterAI.catchable đọc IsImmune).
--   - Vua Sinh Tồn (Config.SelfSave, Tiến 30/12): bị quái bắt thì tự thoát, không nằm bò, rồi chờ CooldownSeconds mới có
--     lại lượt. Xét trước pháo chuột (còn lượt thì không tốn pháo). Attribute SelfSaveAt: giờ server có lại lượt.
--   - Thời gian cứu luôn đúng ReviveHoldSeconds: InteractionService nhân với TaskHoldTime của role,
--     nên HoldSeconds chia ngược lại hệ số đó.
--   Di chuyển bò do MovementService tự bật theo State; ra khỏi chỗ trốn do HidingService tự lo.
-- Lệnh debug: /debug down [tên] · /debug revive [tên] · /debug knock
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

-- Gắn lên character của người đang nằm; InteractionService biến nó thành vật "Revive"
local REVIVE_TAG = "Revivable"

local KnockdownService = {}

KnockdownService.Downed = Signal.new() :: Signal.Signal<Player>
-- p, người cứu (nil nếu tự đứng dậy), cách: "hold" | "auto" | "respawn" | "debug"
KnockdownService.Revived = Signal.new() :: Signal.Signal<Player, Player?, string>

type Down = {
	character: Model?, -- character đang mang tag Revivable
	since: number,     -- giờ server lúc bắt đầu nằm
	untilTime: number, -- giờ server tự đứng dậy (= Attribute DownedUntil)
	hit: number,       -- sanity mất ngay lúc gục
	lost: number,      -- đã trừ bao nhiêu, gồm cả hit
	posAt: number,     -- lần cuối ghi DownedPos (giờ server)
}

local POS_EVERY = 1 -- giây: ghi lại vị trí người đang nằm (bò được) cho minimap đồng đội

local services: { [string]: any } = {}
local downs: { [Player]: Down } = {}
local immuneUntil: { [Player]: number } = {}

local function now(): number
	return workspace:GetServerTimeNow()
end

local function nightIndex(): number
	local director = services.NightDirector
	local night = if director then director.Night() else nil
	return if typeof(night) == "number" and night >= 1 then night else 1
end

local function pick(list: { number }, index: number): number
	return list[math.clamp(index, 1, #list)]
end

-- Người của đêm chưa Dead, tính cả người vừa gục: càng ít người cứu được thì nằm càng ngắn
local function teamSize(): number
	local director = services.NightDirector
	local list = if director then director.Players() else Players:GetPlayers()
	local count = 0
	for _, p in list do
		if services.PlayerState.Get(p) ~= "Dead" then
			count += 1
		end
	end
	return count
end

-- Sanity mất ngay lúc gục. Đang ở dưới HitLeaves sẵn thì không mất
local function hitLoss(p: Player, night: number): number
	local cfg = Config.Knockdown
	return math.clamp(services.SanityService.Get(p) - cfg.HitLeaves, 0, pick(cfg.HitLossByNight, night))
end

local function ownerOf(target: Instance): Player?
	return Players:GetPlayerFromCharacter(target)
end

-- Bỏ người khỏi danh sách nằm: xóa DownedUntil, gỡ tag (InteractionService hủy người đang cứu, frame sau "gone")
-- Vị trí người đang nằm cho minimap của đồng đội (Presentation/Minimap): Attribute DownedPos (Vector3) trên Player.
-- Server ghi vì đồng đội ở xa có thể chưa tải character về máy (StreamingEnabled)
local function writePos(p: Player, down: Down, t: number)
	local character = down.character or p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		p:SetAttribute("DownedPos", root.Position)
	end
	down.posAt = t
end

local function clear(p: Player)
	local down = downs[p]
	downs[p] = nil
	p:SetAttribute("DownedUntil", nil)
	p:SetAttribute("DownedPos", nil)
	if down and down.character then
		CollectionService:RemoveTag(down.character, REVIVE_TAG)
	end
end

-- State vừa thành Downed (bị bắt, hoặc lệnh debug)
local function startDown(p: Player)
	if downs[p] then
		return
	end
	local t = now()
	local character = p.Character
	local night = nightIndex()
	local team = teamSize()
	local seconds = pick(Config.Knockdown.DownedSecondsByPlayers, team)
	local down: Down = {
		character = character,
		since = t,
		untilTime = t + seconds,
		hit = hitLoss(p, night),
		lost = 0,
		posAt = t,
	}
	downs[p] = down
	immuneUntil[p] = nil
	p:SetAttribute("DownedUntil", down.untilTime)
	writePos(p, down, t)
	if character then
		CollectionService:AddTag(character, REVIVE_TAG)
	end
	services.TelemetryService.Log("Downed", { player = p.UserId, night = night })
	print(
		`[Knockdown] {p.Name} nằm bò {seconds}s, mất ngay {down.hit} sanity rồi −1 mỗi {Config.Knockdown.DrainEverySeconds}s`
			.. ` (đêm {night}, {team} người)`
	)
	KnockdownService.Downed:Fire(p)
end

-- API

-- Đỡ người đang nằm dậy. Chỉ có tác dụng khi State đang là Downed.
function KnockdownService.Revive(p: Player, by: Player?, how: string)
	if services.PlayerState.Get(p) ~= "Downed" then
		return
	end
	local down = downs[p]
	local lost = if down then down.lost else 0
	if not services.PlayerState.Request(p, "Alive", `revive:{how}`) then
		return
	end
	clear(p) -- listener PlayerState.Changed đã dọn thì dòng này không làm gì
	immuneUntil[p] = now() + Config.Knockdown.ImmuneSeconds
	services.TelemetryService.Log("Revived", {
		player = p.UserId,
		by = if by then by.UserId else nil,
		how = how,
		sanityLost = lost,
	})
	print(`[Knockdown] {p.Name} đứng dậy ({how}{if by then ", " .. by.Name .. " cứu" else ""}), mất {lost} sanity`)
	KnockdownService.Revived:Fire(p, by, how)
end

function KnockdownService.IsImmune(p: Player): boolean
	local untilTime = immuneUntil[p]
	return untilTime ~= nil and now() < untilTime
end

-- Vua Sinh Tồn vừa bị bắt: còn lượt thì thoát (true). Báo bằng dòng chữ trên ô đồ, như lúc dùng đồ
local function selfSave(p: Player): boolean
	local cfg = Config.SelfSave
	local readyAt = p:GetAttribute("SelfSaveAt")
	if p:GetAttribute("Role") ~= cfg.Role or (type(readyAt) == "number" and now() < readyAt) then
		return false
	end
	local nextAt = now() + cfg.CooldownSeconds
	p:SetAttribute("SelfSaveAt", nextAt)
	immuneUntil[p] = now() + cfg.ImmuneSeconds
	Net.FireClient("Fx", p, "ItemNotice", `You slipped free! Again in {cfg.CooldownSeconds // 60} min`)
	task.delay(cfg.CooldownSeconds, function()
		if p.Parent and p:GetAttribute("SelfSaveAt") == nextAt then
			Net.FireClient("Fx", p, "ItemNotice", "You can slip free again")
		end
	end)
	return true
end

-- Mỗi frame: trừ sanity (cú mất ngay rồi trừ dần theo thời gian đã nằm), hết giờ thì tự đứng dậy

local function update()
	local t = now()
	for p, down in downs do
		local elapsed = math.min(t, down.untilTime) - down.since
		local due = down.hit + math.floor(elapsed / Config.Knockdown.DrainEverySeconds + 1e-6)
		if due > down.lost then
			local delta = due - down.lost
			down.lost = due
			services.SanityService.Change(p, -delta, "downed")
			if downs[p] ~= down then
				continue -- sanity về 0: đã chuyển Dead và được dọn
			end
		end
		if t >= down.untilTime then
			KnockdownService.Revive(p, nil, "auto")
		elseif t - down.posAt >= POS_EVERY then
			writePos(p, down, t)
		end
	end
end

-- Lệnh debug

local function findPlayer(caller: Player, name: string?): Player?
	if name == nil then
		return caller
	end
	for _, p in Players:GetPlayers() do
		if string.lower(p.Name):find(string.lower(name), 1, true) then
			return p
		end
	end
	return nil
end

local function registerDebug()
	services.DebugService.Register("down", function(caller: Player, who: string?)
		local target = findPlayer(caller, who)
		if target == nil then
			print("[Debug] /debug down [tên người chơi]")
			return
		end
		local ok = services.PlayerState.Request(target, "Downed", "debug")
		print(`[Debug] Hạ {target.Name}: {if ok then "được" else "bị từ chối"} (State {services.PlayerState.Get(target)})`)
	end)

	services.DebugService.Register("revive", function(caller: Player, who: string?)
		local target = findPlayer(caller, who)
		if target == nil then
			print("[Debug] /debug revive [tên người chơi]")
			return
		end
		KnockdownService.Revive(target, nil, "debug")
	end)

	services.DebugService.Register("knock", function(_caller: Player)
		local t = now()
		local any = false
		for p, down in downs do
			any = true
			print(
				`[Debug] {p.Name}: nằm, còn {string.format("%.1f", down.untilTime - t)}s`
					.. ` · đã mất {down.lost} sanity (mất ngay {down.hit}) · cứu được: {down.character ~= nil}`
			)
		end
		for p, untilTime in immuneUntil do
			if t < untilTime then
				any = true
				print(`[Debug] {p.Name}: miễn nhiễm còn {string.format("%.1f", untilTime - t)}s`)
			end
		end
		if not any then
			print("[Debug] Không ai đang nằm hay miễn nhiễm")
		end
	end)
end

-- Vòng đời

local function watchPlayer(p: Player)
	p.CharacterRemoving:Connect(function(character)
		local down = downs[p]
		if down and down.character == character then
			CollectionService:RemoveTag(character, REVIVE_TAG)
			down.character = nil
		end
	end)
	-- Character mới trong lúc vẫn Downed (reset, rơi khỏi map): đỡ dậy luôn, không để kẹt State
	p.CharacterAdded:Connect(function()
		if downs[p] then
			KnockdownService.Revive(p, nil, "respawn")
		end
	end)
end

function KnockdownService.Init(s: { [string]: any })
	services = s
end

function KnockdownService.Start()
	services.InteractionService.Register(REVIVE_TAG, {
		-- InteractionService nhân với TaskHoldTime của role; chia ngược để cứu luôn đúng ReviveHoldSeconds
		HoldSeconds = function(p: Player, _target: Instance): number
			local factor = services.RoleService.Stat(p, "TaskHoldTime")
			local scale = if typeof(factor) == "number" and factor > 0 then factor else 1
			return Config.Knockdown.ReviveHoldSeconds / scale
		end,
		States = { "Alive" },
		Text = "Revive",
		CanUse = function(p: Player, target: Instance): boolean
			local owner = ownerOf(target)
			return owner ~= nil and owner ~= p and downs[owner] ~= nil
		end,
		OnComplete = function(p: Player, target: Instance)
			local owner = ownerOf(target)
			if owner and owner ~= p then
				KnockdownService.Revive(owner, p, "hold")
			end
		end,
	})

	services.MonsterAI.Caught:Connect(function(monster: Model, p: Player)
		if selfSave(p) then
			print(`[Knockdown] {p.Name} tự thoát khỏi {monster.Name} (Vua Sinh Tồn)`)
			return
		end
		-- Pháo chuột (GDD 2.6, hợp đồng luồng "Bị quái bắt"): nổ, thoát ra, quái choáng, mất sanity, không nằm bò
		if services.ItemService.Has(p, "PhaoChuot") and services.ItemService.Consume(p, "PhaoChuot") then
			services.MonsterAI.Stun(monster, Config.Items.PhaoChuot.StunSeconds)
			services.SanityService.Change(p, Config.Items.PhaoChuot.Sanity, "PhaoChuot")
			immuneUntil[p] = now() + Config.Knockdown.ImmuneSeconds
			print(`[Knockdown] {p.Name} nổ pháo chuột: thoát khỏi {monster.Name}`)
			return
		end
		if not services.PlayerState.Request(p, "Downed", `caught:{monster.Name}`) then
			print(`[Knockdown] {monster.Name} bắt {p.Name} nhưng không hạ được (State {services.PlayerState.Get(p)})`)
		end
	end)

	services.PlayerState.Changed:Connect(function(p: Player, old: string, new: string)
		if new == "Downed" then
			startDown(p)
		elseif old == "Downed" then
			clear(p) -- đứng dậy, hoặc chết vì hết sanity lúc nằm
		end
	end)

	for _, p in Players:GetPlayers() do
		watchPlayer(p)
	end
	Players.PlayerAdded:Connect(watchPlayer)
	Players.PlayerRemoving:Connect(function(p: Player)
		clear(p)
		immuneUntil[p] = nil
	end)

	registerDebug()
	RunService.Heartbeat:Connect(update)
end

return KnockdownService