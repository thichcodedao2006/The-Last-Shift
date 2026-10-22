--!strict
-- Khóa một bảng và mọi bảng con bên trong: ghi vào sẽ báo lỗi
local function deepFreeze<T>(t: T): T
	for _, v in t :: any do
		if type(v) == "table" and not table.isfrozen(v) then
			deepFreeze(v)
		end
	end
	return table.freeze(t :: any) :: any
end

return deepFreeze