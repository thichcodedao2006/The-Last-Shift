-- Service mẫu để thử Rojo; xóa khi đã có service thật
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)

local HelloService = {}

function HelloService.Init(_services)
	-- chỉ chuẩn bị, chưa gọi service khác
end

function HelloService.Start()
	print("[HelloService] Xin chào từ " .. Config.GameName)
end

return HelloService