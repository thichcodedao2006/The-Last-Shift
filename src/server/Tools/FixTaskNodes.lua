--!strict
-- Tools/FixTaskNodes: sửa dữ liệu TaskNode trên map (không phải code gameplay).
--   1. Node "Đóng cửa sổ" tòa 10 (DonLop_10_B1_*) đặt quá cao, người chơi đứng sát cửa sổ vẫn ngoài tầm
--      tương tác: hạ node xuống giữa cửa sổ.
--   2. Node có Vat trỏ vào cả một Folder (task tắt đèn): Interaction và TaskHighlight chỉ nhận Model / BasePart
--      nên node không có viền, không hiện E. Gắn một công tắc đèn lên bức tường gần node nhất rồi trỏ Vat vào đó.
--      Riêng cầu dao đèn pha (TatDenPha_*) thì trỏ vào hộp điện có sẵn bên cạnh.
-- Cách dùng (Command Bar trong Studio, chế độ Edit):
--      require(game.ServerScriptService.Tools.FixTaskNodes)()                 -- chạy thử: chỉ in, không sửa
--      require(game.ServerScriptService.Tools.FixTaskNodes)({ apply = true }) -- sửa thật; Ctrl+Z để hoàn tác
-- Chạy lại bao nhiêu lần cũng được: chỗ đã đúng thì bỏ qua. Map bị ghi đè thì chạy lại là xong.
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local CollectionService = game:GetService("CollectionService")

local WINDOW_NODE_PATTERN = "^DonLop_10_B1_%d+$"
local WINDOW_NODE_Y = 13.5 -- giữa cửa sổ tầng 1 tòa 10
local SWITCH_HEIGHT = 4.5 -- công tắc cách sàn
local WALL_SEARCH = 15 -- tìm tường trong bán kính này quanh node
local FUSE_BOX_NAME = "HopDien_43" -- hộp điện của task đèn pha

type Options = { apply: boolean? }

local function shortPath(instance: Instance): string
	return (instance:GetFullName():gsub("^Workspace%.CaTrucCuoi%.", ""))
end

local function makePart(name: string, size: Vector3, color: Color3, cframe: CFrame, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.Anchored = true
	part.CanCollide = false
	part.CFrame = cframe
	part.Parent = parent
	return part
end

local function makeSwitch(cframe: CFrame, parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = "CongTacDen"
	model.PrimaryPart = makePart("De", Vector3.new(0.6, 0.9, 0.08), Color3.fromRGB(235, 235, 230), cframe, model)
	makePart("Nut", Vector3.new(0.22, 0.4, 0.08), Color3.fromRGB(200, 200, 195), cframe * CFrame.new(0, 0, -0.07), model)
	model.Parent = parent
	return model
end

-- Bức tường gần node nhất theo 4 hướng ngang, và mặt sàn bên dưới
local function findWall(node: BasePart): (RaycastResult?, RaycastResult?)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { node }
	local best: RaycastResult? = nil
	for _, direction in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local hit = workspace:Raycast(node.Position, direction * WALL_SEARCH, params)
		if hit and hit.Instance.CanCollide and hit.Instance.Transparency < 0.5 then
			if best == nil or hit.Distance < best.Distance then
				best = hit
			end
		end
	end
	local floor = workspace:Raycast(node.Position, Vector3.new(0, -WALL_SEARCH, 0), params)
	return best, floor
end

return function(options: Options?)
	local apply = options ~= nil and options.apply == true
	local recording: string? = nil
	if apply then
		recording = ChangeHistoryService:TryBeginRecording("FixTaskNodes")
	end
	local counts = { done = 0, skipped = 0, ok = 0 }

	for _, instance in CollectionService:GetTagged("TaskNode") do
		if not instance:IsA("BasePart") then
			continue
		end
		local node = instance :: BasePart
		local vat = node:FindFirstChild("Vat")
		local target = if vat and vat:IsA("ObjectValue") then vat.Value else nil

		-- 1. Cửa sổ tòa 10
		if string.match(node.Name, WINDOW_NODE_PATTERN) then
			if math.abs(node.Position.Y - WINDOW_NODE_Y) < 0.01 then
				counts.ok += 1
			else
				print(`[FixTaskNodes] {node.Name}: hạ node từ Y {string.format("%.2f", node.Position.Y)} xuống {WINDOW_NODE_Y}`)
				if apply then
					node.Position = Vector3.new(node.Position.X, WINDOW_NODE_Y, node.Position.Z)
				end
				counts.done += 1
			end
		end

		-- 2. Vat là cả một Folder
		if vat and vat:IsA("ObjectValue") and target and target:IsA("Folder") then
			if string.match(node.Name, "^TatDenPha") then
				local box = target:FindFirstChild(FUSE_BOX_NAME, true)
				if box and (box:IsA("Model") or box:IsA("BasePart")) then
					print(`[FixTaskNodes] {node.Name}: trỏ Vat vào {shortPath(box)}`)
					if apply then
						vat.Value = box
						node:SetAttribute("VatPath", shortPath(box))
					end
					counts.done += 1
				else
					warn(`[FixTaskNodes] {node.Name}: không thấy {FUSE_BOX_NAME} trong {shortPath(target)}, bỏ qua`)
					counts.skipped += 1
				end
			else
				local wall, floor = findWall(node)
				if wall and floor then
					print(`[FixTaskNodes] {node.Name}: gắn công tắc lên {wall.Instance.Name}, cách node {string.format("%.1f", wall.Distance)} stud`)
					if apply then
						local position = Vector3.new(wall.Position.X, floor.Position.Y + SWITCH_HEIGHT, wall.Position.Z)
							+ wall.Normal * 0.04
						local switch = makeSwitch(CFrame.lookAt(position, position + wall.Normal), target)
						vat.Value = switch
						node:SetAttribute("VatPath", shortPath(switch))
						node.Position = position + wall.Normal * 0.1
					end
					counts.done += 1
				else
					warn(`[FixTaskNodes] {node.Name}: không tìm được tường hoặc sàn quanh node, bỏ qua`)
					counts.skipped += 1
				end
			end
		end
	end

	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	print(
		`[FixTaskNodes] {if apply then "ĐÃ SỬA" else "CHẠY THỬ"}: {counts.done} chỗ cần sửa, {counts.skipped} bỏ qua, {counts.ok} đã đúng.`
	)
	return counts
end
