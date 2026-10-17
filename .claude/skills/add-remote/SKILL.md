---
name: add-remote
description: Thêm Remote (client gửi ý định lên server, hoặc server báo xuống client) hay Attribute (trạng thái server gửi cho client) theo hợp đồng của dự án Ca Trực Cuối. Dùng khi cần nối client với server, thêm thao tác mới của người chơi, hoặc thêm trạng thái cho HUD đọc.
argument-hint: "[TênRemote hoặc TênAttribute]"
---

# Thêm Remote hoặc Attribute

Tham số: $ARGUMENTS

Nguyên tắc: client chỉ gửi ý định, server quyết định mọi trạng thái. Remote và Attribute là hợp đồng giữa các cụm, nên cái gì mới cũng phải có trong `docs/contracts.md`.

## Trước khi làm

1. Đọc `docs/contracts.md` (bảng 4.2 Attribute, 4.3 Remote). Đã có cái phù hợp thì dùng lại, không tạo mới.
2. Phải tạo mới thì đây là thay đổi hợp đồng. Xác nhận với người dùng: tên, chiều, dữ liệu, cụm xử lý (Remote) hoặc cụm ghi (Attribute). Thêm một dòng vào bảng tương ứng trong `docs/contracts.md` ngay trong thay đổi này, và nhắc người dùng báo người giữ các cụm liên quan.

## Thêm Remote

1. Kiểm tra `src/shared/Net/` đã có chưa. Chưa có thì dừng: Net thuộc cụm K1, không tự viết thay; báo người dùng.
2. Khai báo trong `src/shared/Net/Remotes.lua`, theo đúng định dạng các mục đã có:

```lua
UseItem = { kind = "RemoteEvent", args = { "number" }, perSecond = 4 }, -- ô 1 hoặc 2
```

   - `kind`: `"RemoteEvent"`. Chỉ dùng `"UnreliableRemoteEvent"` cho dữ liệu gửi liên tục mà mất vài gói cũng không sao, như `Look`.
   - `args`: kiểu của từng tham số. `perSecond`: số lần tối đa mỗi giây.
3. Xử lý phía server trong `Start()` của service thuộc cụm xử lý:

```lua
Net.OnServer("UseItem", function(player: Player, slot: number)
	-- Net đã bỏ gói sai kiểu hoặc vượt perSecond
	if Services.PlayerState.Get(player) ~= "Alive" then
		return
	end
	-- tự kiểm tra thêm khoảng cách, quyền, hồi chiêu bằng dữ liệu phía server
end)
```

   Không tin giá trị client gửi về vị trí, sát thương hay kết quả; tính lại trên server.
4. Phía client gửi bằng hàm client mà `src/shared/Net` cung cấp (đọc file để biết đúng tên hàm, không đoán). Server gửi xuống bằng `Net.FireClient(name, player, ...)` hoặc `Net.FireAll(name, ...)`.

## Thêm Attribute

1. Xác định cụm ghi theo bảng 4.2. Chỉ service của cụm đó gọi `SetAttribute`; cụm khác chỉ đọc.
2. Trạng thái của từng người đặt trên `Player`; trạng thái chung của đêm đặt trên folder `ReplicatedStorage.NightState`.
3. Thời điểm lưu bằng `workspace:GetServerTimeNow()` để client tự đếm ngược.
4. Client đọc bằng `GetAttribute` lúc đầu và `GetAttributeChangedSignal` để cập nhật.
5. Không bao giờ `SetAttribute("State", ...)` ở ngoài `PlayerState`; cụm khác gọi `PlayerState.Request(p, state, reason)`.

## Kết thúc

Tóm tắt cho người dùng: đã thêm gì, ở file nào, dòng nào trong `docs/contracts.md` đã cập nhật, và cần báo người giữ cụm nào.
