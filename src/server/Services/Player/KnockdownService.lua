--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service này dùng để kiểm soát các luật khi một người chơi bị Knock down (nằm, 30s tự hồi lại, ...)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local KnockdownService = {}

KnockdownService.Downed = Signal.new() :: Signal.Signal<Player>
KnockdownService.Revived = Signal.new() :: Signal.Signal<Player, Player?, string> 

function KnockdownService.Revive(p: Player, by: Player?, how: string) end

function KnockdownService.IsImmune(p: Player): boolean
	return false
end

-- Tạm (D1.9): nghe MonsterAI.Caught để kiểm tra quái bắt đúng người. Thân hàm Knockdown làm sau.
local services: { [string]: any } = {}

function KnockdownService.Init(s: { [string]: any })
	services = s
end

function KnockdownService.Start()
	services.MonsterAI.Caught:Connect(function(monster: Model, p: Player)
		print(`[Knockdown] nhận Caught: {monster.Name} bắt {p.Name}`)
	end)
end

return KnockdownService