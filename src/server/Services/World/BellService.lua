--!strict
-- Services/World/BellService (Sinh 25/12) · cái chuông trên quầy cấp phát kho quân trang (nhà 30). Config.Bell.
--   Chuông là Model tên "ChuongQuay" có sẵn trong map; server gắn tag ChuongBam để ai cũng bấm E được, không cần nhận task.
--   Mỗi lần bấm gửi Fx "BellRing" cho mọi người, client Player/Bell phát tiếng 3D tại chuông. Chỉ là tiếng: không gọi quái.
--   Lúc task Records check đang mở bước kéo chuông (TaskNode có Vat trỏ tới chuông) thì nhường nút E cho task.
--   Đếm riêng từng người: bấm đủ Config.Bell.Scare.Rings lần thì gửi Fx "BellScare" cho chính người đó (cảnh hù 2D, client
--   Monsters/BellScareFx), mỗi đêm một lần. Lúc đó đang bị dí hay đang có cảnh hù khác thì chờ lần bấm sau.
-- Lệnh debug: /debug bell → số lần đã bấm của mình | /debug bell reset → đếm lại từ đầu | /debug bell scare → hù ngay
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local BellService = {}

local TAG = "ChuongBam"
local BELL_NAME = "ChuongQuay"
local STEP_TAG = "TaskStep" -- TaskNode của bước đang mở
local TICK_SECONDS = 0.25

local services: { [string]: any } = {}
local rings: { [number]: number } = {} -- UserId → số lần đã bấm trong đêm
local scared: { [number]: boolean } = {} -- UserId đã bị chuông hù đêm nay
local lastRing: { [Instance]: number } = {} -- os.clock() lần kêu gần nhất

local function taskOwns(bell: Instance): boolean
	for _, node in CollectionService:GetTagged(STEP_TAG) do
		local link = node:FindFirstChild("Vat")
		if link and link:IsA("ObjectValue") and link.Value == bell then
			return true
		end
	end
	return false
end

local function refresh()
	local tonight = Config.Bell.Nights[services.NightDirector.Night()] == true
	for _, bell in CollectionService:GetTagged(TAG) do
		local enabled = tonight and not taskOwns(bell)
		if services.InteractionService.IsEnabled(bell) ~= enabled then
			services.InteractionService.SetEnabled(bell, enabled)
		end
	end
	if services.NightDirector.Phase() == "Waiting" then
		table.clear(rings)
		table.clear(scared)
	end
end

local function ring(p: Player, bell: Instance)
	lastRing[bell] = os.clock()
	rings[p.UserId] = (rings[p.UserId] or 0) + 1
	Net.FireAll("Fx", "BellRing", bell)
	local scare = Config.Bell.Scare
	if rings[p.UserId] >= scare.Rings and not scared[p.UserId]
		and services.ScareService.Hold(p, scare.EndAt + scare.FadeSeconds) then
		scared[p.UserId] = true
		Net.FireClient("Fx", p, "BellScare")
	end
end

local function debugCommand(p: Player, action: string?)
	if action == "reset" then
		rings[p.UserId] = nil
		scared[p.UserId] = nil
	elseif action == "scare" then
		Net.FireClient("Fx", p, "BellScare")
	end
	print(`[Debug] {p.Name} đã bấm chuông {rings[p.UserId] or 0} lần, đã bị hù {scared[p.UserId] == true}`)
end

function BellService.Init(s: { [string]: any })
	services = s
end

function BellService.Start()
	services.InteractionService.Register(TAG, {
		HoldSeconds = 0,
		MaxDistance = Config.Bell.Range,
		Text = "Ring the bell",
		CanUse = function(_p: Player, bell: Instance): boolean
			return os.clock() - (lastRing[bell] or 0) >= Config.Bell.GapSeconds
		end,
		OnComplete = ring,
	})
	for _, inst in workspace:GetDescendants() do
		if inst:IsA("Model") and inst.Name == BELL_NAME then
			CollectionService:AddTag(inst, TAG)
		end
	end
	services.DebugService.Register("bell", debugCommand)
	while true do
		refresh()
		task.wait(TICK_SECONDS)
	end
end

return BellService
