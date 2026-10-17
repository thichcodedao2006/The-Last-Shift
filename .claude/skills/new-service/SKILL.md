---
name: new-service
description: Tạo service phía server hoặc controller phía client mới theo khuôn của dự án Ca Trực Cuối (đúng thư mục cụm, --!strict, Init rồi Start, stub đủ API và signal trong hợp đồng). Dùng khi người dùng muốn tạo service, controller hay module hệ thống mới.
argument-hint: "[TênModule] [cụm]"
---

# Tạo service hoặc controller mới

Tham số: $ARGUMENTS (có thể trống; thiếu thông tin gì thì hỏi người dùng).

## 1. Xác định tên, phía và cụm

- Tên viết PascalCase. Nếu module đã có trong kế hoạch ở `CLAUDE.md` thì dùng đúng tên đó (ví dụ `NoiseService`, `NightClock`, `HUD`).
- Chọn thư mục theo cụm:

| Cụm | Server | Client |
|---|---|---|
| K1 Nền tảng | `src/server/Services/Core/` | — |
| K2 Thế giới | `src/server/Services/World/` | — |
| K3 Người chơi | `src/server/Services/Player/` | `src/client/Controllers/Player/` |
| K4 Luật của đêm | `src/server/Services/Night/` | — |
| K5 Quái vật | `src/server/Services/Monsters/` | — |
| K6 Meta & dữ liệu | `src/server/Services/Meta/` | — |
| K7 Trình bày | — | `src/client/Controllers/Presentation/` |

- Kiểm tra tên chưa có ở bất kỳ đâu trong `src/server/Services/` (với service) hoặc `src/client/Controllers/` (với controller), vì Main lưu module theo tên. Trùng thì dừng và báo người dùng.
- Người dùng không giữ cụm này (xem `CLAUDE.local.md` nếu có) thì nhắc họ báo người giữ cụm trước khi tạo.

## 2. Lấy API và signal từ hợp đồng

Đọc `docs/contracts.md`. Nếu module có trong bảng 4.1, tạo đủ các hàm API công khai và signal ghi ở đó dưới dạng stub: hàm trả về giá trị mặc định hợp lý, chưa có logic, để cụm khác code dựa vào được ngay. Không thêm API ngoài hợp đồng; cần thêm thì đề xuất với người dùng và nhắc cập nhật `docs/contracts.md`.

Signal dùng `ReplicatedStorage.Shared.Util.Signal`. Nếu `src/shared/Util/Signal.lua` chưa có thì không tự viết (module đó thuộc cụm K1): để các dòng signal ở dạng chú thích và báo người dùng.

## 3. Viết file theo khuôn

Server, ở `src/server/Services/<Cụm>/<Tên>.lua`:

```lua
--!strict
-- Services/<Cụm>/<Tên> (cụm <tên cụm>)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local <Tên> = {}

-- Signal phát ra (khai báo ở đầu)
<Tên>.SomethingHappened = Signal.new() -- (player: Player, ...)

local Services: any

function <Tên>.Init(services)
	Services = services -- chỉ lưu tham chiếu, chưa gọi service khác
end

function <Tên>.Start()
	-- nối signal và gọi cụm khác ở đây, qua Services.<TênService>
end

-- API công khai (ở cuối)

return <Tên>
```

Client, ở `src/client/Controllers/<Cụm>/<Tên>.lua`: cùng khuôn trên. Lấy người chơi bằng `Players.LocalPlayer`; chỉ đọc trạng thái từ Attribute (`GetAttributeChangedSignal`) và gửi ý định qua Net, không tự quyết định trạng thái.

Chỉ `require` những module thực sự dùng, vì selene báo biến không dùng. Số đặt trong `Config`, dữ liệu đặt trong `Defs`.

## 4. Kết thúc

- Chạy `stylua src` và `selene src` nếu máy có.
- Nhắc người dùng: Main tự nạp module mới, không cần đăng ký thêm; kiểm tra bằng cách Stop, Play lại trong Studio và xem Output không có chữ đỏ.
