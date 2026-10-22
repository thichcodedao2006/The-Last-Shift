--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service này sẽ báo về các hướng sáng của player cho server xử lý
local FlashlightService = {}

function FlashlightService.IsOn(p: Player): boolean
	return false
end

-- Nhận hướng đèn đang chiếu (có thể sử dụng cho Monster)
function FlashlightService.Look(p: Player): Vector3
	local char = p.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return if root then root.CFrame.LookVector else Vector3.new(0, 0, -1)
end

function FlashlightService.Flick(p: Player) end
function FlashlightService.Recharge(p: Player) end

return FlashlightService