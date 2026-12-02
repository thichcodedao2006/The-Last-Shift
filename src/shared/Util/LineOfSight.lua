--!strict
-- Shared/Util/LineOfSight
-- Từ một điểm có nhìn thấy vật không: tia tới tâm khung bao hoặc tới pivot của vật không bị vật khác chắn.
-- Thử 2 điểm vì pivot của cửa hay tủ có thể nằm ở bản lề, sát tường.
-- Part không va chạm và gần như trong suốt (vùng tag, trigger) không tính là chắn. Khối va chạm vô hình có
-- CanQuery = false (Hitbox_Gop bọc đồ đạc, khối ChanLeo_* của FurnitureBlocker) cũng không chắn: Roblox chỉ áp dụng
-- CanQuery khi CanCollide = false, nên tia vẫn chạm các khối này và chặn nhầm nút E (Thành 02/12).
-- Vật có ObjectValue "Vat" (TaskNode là Part ẩn đặt trong vật thật, World Contract): chạm vào Vat cũng là thấy vật.
-- Client (Interaction) và server (InteractionService) dùng chung để hai bên quyết định giống nhau.
local LineOfSight = {}

local MAX_PASSES = 4 -- xuyên tối đa bấy nhiêu part trong suốt
local SEE_THROUGH = 0.9 -- part không va chạm và trong hơn mức này thì tia đi xuyên

-- Tâm khung bao: dùng để đo hướng nhìn tới vật (pivot có thể lệch ra mép)
function LineOfSight.CenterOf(target: Instance): Vector3?
	if target:IsA("BasePart") then
		return target.Position
	elseif target:IsA("Model") then
		local cframe = target:GetBoundingBox()
		return cframe.Position
	end
	return nil
end

local function pointsOf(target: Instance): { Vector3 }
	if target:IsA("BasePart") then
		return { target.Position }
	elseif target:IsA("Model") then
		local cframe = target:GetBoundingBox()
		return { cframe.Position, target:GetPivot().Position }
	end
	return {}
end

-- Vật thật mà marker ẩn trỏ tới (ObjectValue "Vat"), nếu có
local function visualOf(target: Instance): Instance?
	local vat = target:FindFirstChild("Vat")
	return if vat and vat:IsA("ObjectValue") then vat.Value else nil
end

local function clearTo(from: Vector3, to: Vector3, target: Instance, ignore: { Instance }): boolean
	local visual = visualOf(target)
	local list = table.clone(ignore)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	for _ = 1, MAX_PASSES do
		params.FilterDescendantsInstances = list
		local hit = workspace:Raycast(from, to - from, params)
		if hit == nil then
			return true -- không chạm gì trên đường tới điểm
		end
		local part = hit.Instance
		if part == target or part:IsDescendantOf(target) then
			return true -- chạm chính vật đó trước (ví dụ cánh tủ)
		end
		if visual and (part == visual or part:IsDescendantOf(visual)) then
			return true -- chạm vật thật bao quanh marker ẩn (xe máy, tủ chìa khoá)
		end
		if part:IsA("BasePart") and part.Transparency >= SEE_THROUGH and (not part.CanCollide or not part.CanQuery) then
			table.insert(list, part) -- vùng vô hình: bắn lại, bỏ qua part này
		else
			return false -- tường hoặc vật khác chắn
		end
	end
	return false
end

-- `ignore`: thường là nhân vật của người nhìn
function LineOfSight.CanSee(from: Vector3, target: Instance, ignore: { Instance }): boolean
	for _, point in pointsOf(target) do
		if clearTo(from, point, target, ignore) then
			return true
		end
	end
	return false
end

return LineOfSight