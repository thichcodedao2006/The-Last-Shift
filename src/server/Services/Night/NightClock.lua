--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service dùng để kiểm soát thời gian của game
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local NightClock = {}

NightClock.HourChanged = Signal.new() :: Signal.Signal<number>  -- giờ mới 0–6 (đề xuất)
NightClock.MarkReached = Signal.new() :: Signal.Signal<number>  -- phút game của mốc (đề xuất)
NightClock.Locked = Signal.new() :: Signal.Signal<()>
NightClock.Alarm = Signal.new() :: Signal.Signal<()>
NightClock.Dawn = Signal.new() :: Signal.Signal<()>

function NightClock.Now(): number
	return 0 -- phút game 0–360
end

function NightClock.Advance(min: number) end
function NightClock.Hold(reason: string) end
function NightClock.Release(reason: string) end

function NightClock.LockedMinutes(): number
	return 0
end

function NightClock.Init(_services)
	local nightState = Instance.new("Folder")
	nightState.Name = "NightState"
	nightState:SetAttribute("Night", 1)
	nightState:SetAttribute("Clock", 0)
	nightState:SetAttribute("Locked", false)
	nightState:SetAttribute("Alarm", false)
	nightState:SetAttribute("TasksDone", 0)
	nightState:SetAttribute("TasksMin", 0)
	nightState:SetAttribute("TasksTotal", 0)
	nightState.Parent = ReplicatedStorage
end

return NightClock