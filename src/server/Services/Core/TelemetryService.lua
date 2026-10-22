--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service này dùng để ghi lại các thông tin sự kiện cần thiết khi playtest
local TelemetryService = {}

function TelemetryService.Log(event: string, data: { [string]: any }?)
	
end

return TelemetryService