--!strict
-- script này được tạo ra chỉ để test debug, sau khi các phần khác thêm lệnh vào thì sẽ xóa sau
local TmpDebugTest = {}
local Services: any

function TmpDebugTest.Init(services)
	Services = services
end

function TmpDebugTest.Start()
	Services.DebugService.Register("echo", function(p, ...)
		print("[echo]", p.Name, ...)
	end)
	Services.DebugService.Register("boom", function()
		error("lỗi thử")
	end)
end

return TmpDebugTest
