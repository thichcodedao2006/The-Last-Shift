--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service này chứa hành vi chung của tất cả loại quái trong trò chơi
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

local MonsterAI = {}

MonsterAI.ChaseStarted = Signal.new() :: Signal.Signal<Model, Player> 
MonsterAI.ChaseEnded = Signal.new() :: Signal.Signal<Model>           
MonsterAI.Caught = Signal.new() :: Signal.Signal<Model, Player>       

-- trả thằng về Model quái chứ không chỉ Humanoid
function MonsterAI.Spawn(kind: string, zone: number): Model?
	return nil 
end

function MonsterAI.SetMode(mode: Types.MonsterMode) end

function MonsterAI.Stun(monster: Model, sec: number) end

return MonsterAI