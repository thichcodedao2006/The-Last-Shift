--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service này dùng để kiểm soát trạng thái Sanity (độ tỉnh táo) của người chơi

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Config = require(ReplicatedStorage.Shared.Config)

local SanityService = {}

SanityService.Died = Signal.new() :: Signal.Signal<Player>

function SanityService.Change(p: Player, delta: number, reason: string) end

function SanityService.Get(p: Player): number
	return Config.Sanity.Max -- giá trị default, sẽ đổi sau này
end

return SanityService