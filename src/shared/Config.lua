-- Mọi con số cân bằng của game nằm ở đây (GDD mục 4)
local Config = {}

Config.GameName = "The Last Shift"

Config.Night = {
	RealMinutes = 34,    -- 0h -> 6h nếu không ai làm task
	MinutesPerTask = 18, -- mỗi task xong nhảy thêm 18 phút giờ game
}

return Config