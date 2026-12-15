--!strict
-- Controllers/Presentation/PowerEventAudio (cụm K7 Trình bày, phía client)
-- Âm của sự kiện cúp điện (server: Services/Night/EventDirector). Chỉ đọc Attribute:
--   NightState.PowerWarnAt có giá trị → loa báo (2D)
--   NightState.PowerOut false → true: tiếng cúp điện (2D); true → false: tiếng có điện lại (2D)
--   Trạm (tag PowerStation) CauDaoXuong false → true: tiếng kéo cầu dao (3D tại cầu dao)
-- Âm đang dùng tạm file có sẵn, đổi id ở SOUNDS khi có file riêng.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Audio = require(script.Parent.Audio)

local PowerEventAudio = {}

local SOUNDS = {
	Warn = "Mot_LoaThongBao",
	Off = "Mot_CauDao",
	On = "Mot_CauDao",
	Breaker = "Mot_CauDao",
}

local function watchStation(station: Instance)
	local was = station:GetAttribute("CauDaoXuong") == true
	station:GetAttributeChangedSignal("CauDaoXuong"):Connect(function()
		local down = station:GetAttribute("CauDaoXuong") == true
		if down and not was then
			local pos = if station:IsA("Model") then station:GetPivot().Position
				elseif station:IsA("BasePart") then station.Position
				else nil
			if pos then
				Audio.PlayAt(SOUNDS.Breaker, pos)
			end
		end
		was = down
	end)
end

function PowerEventAudio.Start()
	local nightState = ReplicatedStorage:WaitForChild("NightState")
	nightState:GetAttributeChangedSignal("PowerWarnAt"):Connect(function()
		if nightState:GetAttribute("PowerWarnAt") ~= nil then
			Audio.Play2D(SOUNDS.Warn)
		end
	end)
	local wasOut = nightState:GetAttribute("PowerOut") == true
	nightState:GetAttributeChangedSignal("PowerOut"):Connect(function()
		local out = nightState:GetAttribute("PowerOut") == true
		if out ~= wasOut then
			Audio.Play2D(if out then SOUNDS.Off else SOUNDS.On)
		end
		wasOut = out
	end)
	for _, station in CollectionService:GetTagged("PowerStation") do
		watchStation(station)
	end
	CollectionService:GetInstanceAddedSignal("PowerStation"):Connect(watchStation)
end

return PowerEventAudio
