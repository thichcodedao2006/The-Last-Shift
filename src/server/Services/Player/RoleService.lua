--!strict
-- Nhận nhân vật đã chọn ở lobby (teleport data Roles, PadService gửi) và ghi Attribute cho người chơi:
--   Role: mã role, HUD đọc. VaiTro: cùng mã, MacDongPhuc nghe để mặc đồ.
-- Stat(p, tên): hệ số của nhân vật người đó đang chơi, lấy ở Config.Roles. Chưa có nhân vật hoặc chỉ số không ghi thì 1.
-- Lệnh debug: /debug role <mã role> | off (đổi nhân vật của mình, sanity cả nhóm về đầy)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local RoleDefs = require(ReplicatedStorage.Shared.Defs.RoleDefs)

local RoleService = {}

local services: { [string]: any } = {}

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

function RoleService.Init(s: { [string]: any })
	services = s
end

function RoleService.Start()
	Players.PlayerAdded:Connect(assign)
	for _, p in Players:GetPlayers() do
		assign(p)
	end

	services.DebugService.Register("role", function(p: Player, value: string?)
		local role = if value and RoleDefs[value] then value else nil
		if role == nil and value ~= "off" then
			print("[Debug] /debug role ThayCung | BayCho | Takudo | VuaSinhTon | off")
			return
		end
		p:SetAttribute("Role", role)
		p:SetAttribute("VaiTro", role)
		services.SanityService.ResetAll() -- MaxSanity tính lại theo nhân vật
		print(`[Debug] {p.Name}: nhân vật {role or "không có"}`)
	end)
end

function RoleService.Stat(p: Player, name: string): number
	local role = p:GetAttribute("Role")
	local stats = if type(role) == "string" then Config.Roles[role] else nil
	return if stats then stats[name] or 1 else 1
end

return RoleService
