--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service này dùng để lưu trữ trạng thái của người chơi, thể hiện trạng thái ra khi đưa cho client
-- Chỉ thể hiện việc chuyển trạng thái người chơi, không cần lý do
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

local PlayerState = {}

PlayerState.Changed = Signal.new() :: Signal.Signal<Player, Types.PlayerStateName, Types.PlayerStateName>

function PlayerState.Get(p: Player): Types.PlayerStateName
	return (p:GetAttribute("State") or "Alive") :: Types.PlayerStateName
end

function PlayerState.Request(p: Player, state: Types.PlayerStateName, _reason: string): boolean
	-- stub: đồng ý mọi lời xin, chưa kiểm tra luật
	local old: Types.PlayerStateName = PlayerState.Get(p)
	p:SetAttribute("State", state)
	PlayerState.Changed:Fire(p, old, state)
	return true
end

function PlayerState.Start()
	Players.PlayerAdded:Connect(function(p)
		p:SetAttribute("State", "Alive")
	end)
end

return PlayerState