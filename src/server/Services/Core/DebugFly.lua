--!strict
-- Services/Core/DebugFly (lệnh debug, cụm K1 Nền tảng)
-- Bay xuyên vật để đi soi map, đặt tuyến, xem quái. Server chỉ bật/tắt Attribute DebugFly (tốc độ, stud/giây)
-- trên người chơi; client (Controllers/Debug/Fly) đọc Attribute rồi tự bay, vì nhân vật do client điều khiển.
-- Lệnh debug: /debug fly [tốc độ]  -- bật/tắt bay (mặc định 50 stud/giây)
--             /debug fly off       -- tắt
-- Khi bay: WASD theo hướng camera, Space lên, Ctrl trái xuống, giữ Shift bay nhanh gấp đôi.
-- Tăng tốc chạy bộ (không bay) đã có sẵn: /debug fast [hệ số] | /debug fast off (MovementService).
local ATTRIBUTE = "DebugFly"
local DEFAULT_SPEED = 50

local DebugFly = {}

local services: { [string]: any } = {}

local function flyCommand(p: Player, value: string?)
	local speed = tonumber(value)
	local on = if value == "off" then false elseif speed then true else p:GetAttribute(ATTRIBUTE) == nil
	if on then
		local s = math.clamp(speed or DEFAULT_SPEED, 1, 500)
		p:SetAttribute(ATTRIBUTE, s)
		print(`[DebugFly] {p.Name} bay, {s} stud/giây (tắt: /debug fly off)`)
	else
		p:SetAttribute(ATTRIBUTE, nil)
		print(`[DebugFly] {p.Name} tắt bay`)
	end
end

function DebugFly.Init(s: { [string]: any })
	services = s
end

function DebugFly.Start()
	services.DebugService.Register("fly", flyCommand)
end

return DebugFly
