--!strict
-- Hiện là stub. Chỉ sử dụng để các Service khác gọi mà không báo lỗi, chưa có thân hàm
-- Service này sử dụng cho quái, giúp cho quái phát hiện người chơi dễ hơn theo một thông số nào đó
local Detection = {}

-- Trả về một con số là độ dễ hơn của một thuộc tính giúp quái phát hiện dễ hơn
-- VD: ánh sáng, tầm nhìn, sanity, ...
function Detection.Multiplier(monster: Model, p: Player): number
	return 1
end

return Detection