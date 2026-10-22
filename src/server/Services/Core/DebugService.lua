--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service này phục vụ cho việc Debug và Test tính năng
-- VD: ta muốn đồng hồ chạy đến 5h luôn chứ không phải chơi từ đầu đến 5h
local DebugService = {}

local commands: { [string]: (p: Player, ...string) -> () } = {}

-- Đăng ký một lệnh, ví dụ Register("clock", function(p, minutes) ... end)
function DebugService.Register(name: string, fn: (p: Player, ...string) -> ())
	commands[name] = fn
end

return DebugService