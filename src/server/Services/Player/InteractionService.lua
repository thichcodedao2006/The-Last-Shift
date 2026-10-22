--!strict
-- -- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service dùng để kiểm soát sự tương tác của Player với các object, item, ...
local InteractionService = {}

export type Spec = {
	HoldSeconds: number,                                     -- số giây giữ E, trước hệ số TaskSpeed
	MaxDistance: number?,                                    -- mặc định lấy trong Config sau này
	CanUse: ((p: Player, target: Instance) -> boolean)?,     -- điều kiện thêm, ví dụ "đang cầm chìa"
	OnComplete: (p: Player, target: Instance) -> (),         -- gọi khi giữ đủ thời gian
}

local specs: { [string]: Spec } = {}

function InteractionService.Register(tag: string, spec: Spec)
    -- Stub hiện chỉ lưu trữ lại món đồ theo tên của nó, chưa xử lý gì thêm
	specs[tag] = spec 
end

return InteractionService