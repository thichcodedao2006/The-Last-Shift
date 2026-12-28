--!strict
-- Nhận nhân vật đã chọn ở lobby (teleport data Roles, PadService gửi) và ghi Attribute cho người chơi:
--   Role: mã role, HUD đọc. VaiTro: cùng mã, MacDongPhuc nghe để mặc đồ.
-- Stat hiện là stub: mọi role có chỉ số như nhau.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RoleDefs = require(ReplicatedStorage.Shared.Defs.RoleDefs)

local RoleService = {}

local function assign(p: Player)
	local data = (p:GetJoinData() :: any).TeleportData
	local roles = if typeof(data) == "table" then data.Roles else nil
	local role = if typeof(roles) == "table" then roles[tostring(p.UserId)] else nil
	-- Teleport data đi qua client nên có thể bị sửa: chỉ nhận mã có thật
	if typeof(role) == "string" and RoleDefs[role] then
		p:SetAttribute("Role", role)
		p:SetAttribute("VaiTro", role)
	end
end

function RoleService.Start()
	Players.PlayerAdded:Connect(assign)
	for _, p in Players:GetPlayers() do
		assign(p)
	end
end

function RoleService.Stat(p: Player, name: string): number
	return 1
end

return RoleService
