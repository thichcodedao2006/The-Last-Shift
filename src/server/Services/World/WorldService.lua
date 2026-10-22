--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service dùng để thông báo vị trí của các khu vực trên map cho các Service khác
local CollectionService = game:GetService("CollectionService")

local WorldService = {}

function WorldService.ZoneOf(pos: Vector3): number
	return 0
end

function WorldService.Tagged(tag: string): { Instance }
	return CollectionService:GetTagged(tag)
end

function WorldService.IsSafe(pos: Vector3): boolean
	return false
end

return WorldService