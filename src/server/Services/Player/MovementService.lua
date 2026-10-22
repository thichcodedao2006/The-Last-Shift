--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service sử dụng để kiểm soát sự thay đổi tốc độ của người chơi
local MovementService = {}

function MovementService.SetCrawl(p: Player, on: boolean) end

function MovementService.AddSpeed(p: Player, id: string, mult: number, sec: number) end

return MovementService