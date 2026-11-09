--!strict
-- Phần lớn vẫn là stub: Give/Has/Consume chưa có thân hàm thật.
-- Service kiểm soát việc sử dụng và possess các Item.
-- FlashlightService có luật riêng (Downed vẫn giữ đèn).
-- Lệnh debug: /debug item use <id>
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local PlayerState = require(script.Parent.PlayerState)
local DebugService = require(script.Parent.Parent.Core.DebugService)

local ItemService = {}

ItemService.Used = Signal.new() :: Signal.Signal<Player, string, Vector3>

local USE_STATES: { [string]: boolean } = { Alive = true }

-- Người chơi có được dùng đồ lúc này không; trả thêm lý do khi bị chặn
function ItemService.CanUse(p: Player): (boolean, string?)
	local state = PlayerState.Get(p)
	if not USE_STATES[state] then
		return false, `State {state}`
	end
	return true, nil
end

-- Đưa món đồ mà người chơi tương tác cho Player
function ItemService.Give(p: Player, id: string): boolean
	return false
end

-- Kiểm tra nếu đang sở hữu món đồ
function ItemService.Has(p: Player, id: string): boolean
	return false
end

-- Sử dụng đồ đang có. Mọi đường dùng đồ phải đi qua đây để giữ luật CanUse
function ItemService.Consume(p: Player, id: string): boolean
	if not ItemService.CanUse(p) then
		return false
	end
	return false -- TODO: thân hàm thật (trừ khỏi túi, bắn Used)
end

function ItemService.Start()
	DebugService.Register("item", function(p: Player, action: string?, id: string?)
		if action == "use" then
			local ok, reason = ItemService.CanUse(p)
			print(`[Item] {p.Name} dùng {id or "?"}: {if ok then "được phép (Consume chưa có thân hàm)" else `bị chặn: {reason}`}`)
		else
			print("[Item] Cách dùng: /debug item use <id>")
		end
	end)
end

return ItemService