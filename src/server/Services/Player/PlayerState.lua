--!strict
-- Services/Player/PlayerState 
-- Sổ trạng thái người chơi. Chỉ module này ghi Attribute "State" của Player
-- Cụm khác xin đổi bằng Request; chuyển sai luật thì trả về false.
-- VD từ Hide không thể qua Downed (bị knock out)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local TelemetryService = require(script.Parent.Parent.Core.TelemetryService)
local DebugService = require(script.Parent.Parent.Core.DebugService)

type State = Types.PlayerStateName

local PlayerState = {}

-- p, old, new
PlayerState.Changed = Signal.new() :: Signal.Signal<Player, State, State>

-- Bảng chuyển hợp lệ: đang là [khóa ngoài] thì được chuyển sang [khóa trong].
-- Alive → Dead và Hiding → Dead (sanity về 0 ngoài lúc nằm bò)
-- Hiding → Downed: quái bắt được người ở chỗ trốn chưa khuất (cửa tủ còn hở, bị thấy lúc chui vào)
local ALLOWED: { [State]: { [State]: boolean } } = {
	Alive = { Hiding = true, Downed = true, Dead = true },
	Hiding = { Alive = true, Downed = true, Dead = true },
	Downed = { Alive = true, Dead = true },
	Dead = {},
}

local states: { [Player]: State } = {}

local function setup(p: Player)
	states[p] = "Alive"
	p:SetAttribute("State", "Alive")
end

function PlayerState.Get(p: Player): State
	return states[p] or "Alive"
end

function PlayerState.Request(p: Player, state: State, reason: string): boolean
	if states[p] == nil then
		return false
	end
	local old = states[p]
	if old == state then
		return false -- không có gì để đổi
	end
	if not ALLOWED[old :: any][state] then
		return false
	end

	states[p] = state
	p:SetAttribute("State", state)
	TelemetryService.Log("state", { userId = p.UserId, from = old, to = state, reason = reason })
	PlayerState.Changed:Fire(p, old :: any, state)
	return true
end

function PlayerState.Start()
	for _, p in Players:GetPlayers() do
		setup(p)
	end
	Players.PlayerAdded:Connect(setup)
	Players.PlayerRemoving:Connect(function(p)
		states[p] = nil
	end)
	DebugService.Register("state", function(p, target)
		local ok = PlayerState.Request(p, target :: any, "debug")
		print(`[PlayerState] {p.Name} xin {target}: {if ok then "được" else "bị từ chối"} (giờ là {PlayerState.Get(p)})`)
	end)
end

return PlayerState