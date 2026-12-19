--!strict
-- Services/Monsters/GuardSkinService (cụm K5 Quái vật)
-- Mỗi Guard xuất hiện mang 1 trong 3 skin art gửi 18/12 (standard / tanktop / backpack).
-- Không sửa MonsterAI: lúc một Guard được đưa vào Workspace, thay Guard_Rig VÀ folder Animations của nó
-- bằng bộ của 1 skin ngẫu nhiên, trước khi MonsterAnimation nạp animation (việc đó chạy ở Heartbeat sau).
--   - Rig theo skin: ServerStorage.MonsterSkins.Guard/<skin> (đặt sẵn theo toạ độ của mẫu ServerStorage.Monsters.Guard)
--   - Anim theo skin: ServerStorage.MonsterSkins.GuardAnims/<skin> (mỗi skin tư thế gốc khác nhau nên cần bộ anim riêng)
-- Trước đây là Script rời ServerScriptService.GuardSkinNgauNhien (chỉ có trong place), chuyển vào repo 19/12.
local ServerStorage = game:GetService("ServerStorage")

local GUARD_NAME = "Guard"
local RIG_NAME = "Guard_Rig"
local ANIMS_NAME = "Animations"
local CHOSEN_ATTR = "SkinDaChon"

local GuardSkinService = {}

local function applyRandomSkin(guard: Model)
	if guard:GetAttribute(CHOSEN_ATTR) then
		return
	end
	guard:SetAttribute(CHOSEN_ATTR, true)

	local monsters = ServerStorage:FindFirstChild("Monsters")
	local template = monsters and monsters:FindFirstChild(GUARD_NAME)
	local skins = ServerStorage:FindFirstChild("MonsterSkins")
	local rigs = skins and skins:FindFirstChild(GUARD_NAME)
	local animSets = skins and skins:FindFirstChild("GuardAnims")
	local root = guard:FindFirstChild("HumanoidRootPart")
	local templateRoot = template and template:FindFirstChild("HumanoidRootPart")
	local oldRig = guard:FindFirstChild(RIG_NAME)
	if not (rigs and animSets and root and templateRoot and oldRig) then
		return
	end
	if not (root:IsA("BasePart") and templateRoot:IsA("BasePart")) then
		return
	end

	local choices = rigs:GetChildren()
	if #choices == 0 then
		return
	end
	local chosen = choices[math.random(#choices)]
	local animSet = animSets:FindFirstChild(chosen.Name)
	if not (chosen:IsA("Model") and animSet) then
		return
	end

	-- Trùng skin với rig sẵn có thì giữ rig, nhưng VẪN thay folder Animations bên dưới
	-- (bản cũ return sớm ở đây nên Guard random trúng standard không có anim).
	if oldRig:GetAttribute("Skin") ~= chosen.Name then
		local newRig = chosen:Clone()
		newRig.Name = RIG_NAME
		newRig:PivotTo(root.CFrame * templateRoot.CFrame:ToObjectSpace(chosen:GetPivot()))
		for _, d in newRig:GetDescendants() do
			if d:IsA("WeldConstraint") then
				d.Part0 = root
			end
		end
		oldRig:Destroy()
		newRig.Parent = guard
	end

	local oldAnims = guard:FindFirstChild(ANIMS_NAME)
	if oldAnims then
		oldAnims:Destroy()
	end
	local anims = animSet:Clone()
	anims.Name = ANIMS_NAME
	anims.Parent = guard
end

function GuardSkinService.Init(_services: { [string]: any }) end

function GuardSkinService.Start()
	workspace.ChildAdded:Connect(function(child: Instance)
		if child.Name == GUARD_NAME and child:IsA("Model") then
			applyRandomSkin(child)
		end
	end)
end

return GuardSkinService
