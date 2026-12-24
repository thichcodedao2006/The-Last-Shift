# Gợi ý cảnh kinh dị cho các task Đêm 1 · Ca Trực Cuối

Cập nhật: 25/12/2026. Cảnh 0 đã làm xong, cảnh 1 đến 6 mới là ý tưởng, chưa có code.

## Tóm tắt

| Số | Task | Mã mẫu | Lúc xảy ra | Cảnh | Trạng thái |
|---|---|---|---|---|---|
| 0 | Tidy the classroom | `DonLop` | Sau khi xoá bảng | Đèn nhấp nháy, chữ "DIE !!!" tự hiện kèm tiếng rít | Đã làm |
| 1 | Shut down the speakers | `TatLoa` | Sau khi tắt tủ điện | Loa vẫn thì thầm, bóng người trên sân khấu | Ý tưởng, nên làm thứ hai |
| 2 | File the records | `CatHoSo` | Trong lúc xếp hồ sơ | Tiếng bước chân dừng sau lưng, cửa tự đóng | Ý tưởng |
| 3 | Lock up the block | `DongKhoi` | Trong lúc bẻ khoá | Có người gõ cửa từ bên trong | Ý tưởng, nên làm trước |
| 4 | Shut off the taps | `KhoaVoi` | Sau khi khoá vòi cuối | Mọi vòi tự mở lại, chảy nước đỏ | Ý tưởng |
| 5 | Return the car keys | `ThuChiaXe` | Sau khi rút chìa | Đèn xe tự bật, có người đứng trong luồng đèn | Ý tưởng |
| 6 | Turn off the floodlights | `TatDenPha` | Sau khi kéo cầu dao | Bóng người dưới cột đèn, mỗi lần chớp lại gần hơn | Ý tưởng |

## Đã làm

### 0. Tidy the classroom: chữ "DIE !!!"
- Xoá xong một bảng thì đèn phòng đó nhấp nháy liên tục, tới khi có người làm bước tắt đèn của phòng. Đèn đã tắt trước thì chỉ nhấp nháy 30 giây.
- Chữ đỏ nguệch ngoạc được viết từng nét trong khoảng 6 giây, nét nào cũng có tiếng rít. Chữ ở lại tới hết đêm, mọi người chơi đều thấy.
- Chỉ có ở Đêm 1, không trừ sanity.
- Nhánh `sinh/classroom-die-board`. Thông số ở `Config.BoardScare`. Thử nhanh: `/debug die`, `/debug die off`.
- Chưa thử: tự tay lau bảng trong mini game, chơi nhiều người.

## Gợi ý chi tiết

### 1. Shut down the speakers (Hội trường 12)
- **Lúc xảy ra:** sau bước tắt tủ điện, kéo sang bước thu micro.
- **Diễn biến:** điện đã tắt nhưng loa vẫn rè lên, rồi có giọng thì thầm. Khi người chơi thu micro, đèn sân khấu tự bật và có bóng người đứng giữa sân khấu, chớp tắt một cái là mất.
- **Vì sao nên làm:** task này luôn được bốc trong Đêm 1 nên ai cũng gặp.
- **Cần có:** tiếng loa rè, giọng thì thầm, model bóng người, đèn sân khấu.

### 2. File the records (tòa 01, 07, 10, 12)
- **Lúc xảy ra:** trong mini game xếp hồ sơ lên kệ.
- **Diễn biến:** tiếng bước chân đi vào phòng và dừng ngay sau lưng. Xếp xong quay lại thì không có ai, nhưng cánh cửa vừa mở đã đóng.
- **Cần có:** tiếng bước chân (game đã có `Hu_BuocTheo`), đóng cửa qua `DoorService`.

### 3. Lock up the block (tòa 01, 07)
- **Lúc xảy ra:** trong lúc bẻ khoá cửa.
- **Diễn biến:** có ai đó gõ lại từ bên trong, càng gần xong gõ càng dồn dập. Khoá mở ra thì im bặt, phòng trống.
- **Vì sao nên làm trước:** dùng tiếng động là chính nên làm nhanh, và hù đúng lúc người chơi đang kẹt trong mini game.
- **Cần có:** tiếng gõ cửa, biết tiến độ của mini game bẻ khoá.

### 4. Shut off the taps (nhà vệ sinh 01, 16, 37)
- **Lúc xảy ra:** sau khi khoá vòi cuối cùng.
- **Diễn biến:** mọi vòi tự mở lại cùng lúc, chảy nước đỏ vài giây rồi tự tắt. Task vẫn tính là xong.
- **Cần có:** đổi màu nước nhỏ giọt có sẵn ở vòi, tiếng nước chảy mạnh.

### 5. Return the car keys (bãi xe 44)
- **Lúc xảy ra:** ngay sau khi rút chìa khỏi một chiếc xe.
- **Diễn biến:** đèn xe đó tự bật, còi kêu một tiếng, trong luồng đèn có người đứng im. Đèn tắt là biến mất.
- **Cần có:** đèn trên xe máy, tiếng còi, model bóng người.

### 6. Turn off the floodlights (sân 43)
- **Lúc xảy ra:** sau khi kéo cầu dao.
- **Diễn biến:** đèn tắt dần từng cái. Cái cuối chớp lên lần nữa thì thấy bóng người đứng dưới cột, lần chớp sau đã gần hơn.
- **Cần có:** tắt đèn pha lần lượt, model bóng người.

## Đề xuất chung
- Thứ tự làm: số 3, rồi số 1, các cảnh còn lại chọn sau.
- Mỗi đêm chỉ nên xảy ra 2 đến 3 cảnh, chọn ngẫu nhiên, để chơi lại vẫn bất ngờ.
- Cảnh 1, 5 và 6 có thể dùng chung một model bóng người.

## Cần quyết định
- Làm cảnh nào.
- Các cảnh này có trừ sanity không. Cảnh 0 hiện không trừ.
- Cảnh hiện cho mọi người chơi cùng thấy, hay chỉ người đang làm task.
