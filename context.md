# Context phiên làm việc · Ca Trực Cuối (The Last Shift) · 15/12/2026

## Môi trường
- Repo: `D:\Truongpham-code\RobloxProject\Project\The-Last-Shift`, nhánh `main`, Rojo 7.7.1 (rokit). Chỉ có code Luau, không có file .rbxl.
- Hai project Rojo: `map.project.json` (place Night: `src/server`, `src/client`, `src/shared`) và `lobby.project.json` (`src/lobby`). Không còn `default.project.json` (CLAUDE.md vẫn nhắc tên này).
- Studio đang mở: "Bản demo 02" (placeId 116099872839467), `Workspace.DemCoDinh = 2`, nghĩa là place khoá ở Đêm 2.
- Quy ước: node, Part, map thì sửa trực tiếp trong Studio. Code thì sửa trong folder repo, vì Rojo ghi đè script trong Studio.
- Quy ước theo đêm: Attribute `Dem` ("1", "1,2"). Không có `Dem` thì dùng mọi đêm, `Dem = ""` thì không dùng đêm nào. Áp dụng cho TaskNode, SpawnLocation, TaskBoard và Part tag `ChanKhu`.

## Đã làm trong code (sửa trong folder, CHƯA commit)
- `src/shared/Defs/TaskDefs.lua`: `NightTemplates[2] = { "DoRadio", "KiemKe", "KhoaVoi" }`.
- `src/shared/Config.lua`:
  - `RulesByNight[2].Groups = { "DoRadio_21", "KiemKe_27", "KhoaVoi_17" }`, `Fixed = { "DoRadio_21", "KiemKe_27" }`.
  - Thêm `Config.Night.ChanKhuTag = "ChanKhu"` kèm chú thích quy ước `Dem`.
- `src/server/Services/Night/TaskClaim.lua`: `boardForNight()`, chỉ bật bảng giao task có `Dem` chứa đêm hiện tại và bỏ qua bản sao lưu ngoài Workspace.
- `src/server/Services/Night/NightDirector.lua`:
  - `usedTonight()`, `spawnForNight()`: chỉ bật SpawnLocation của đêm. Gọi ngay khi Start (đọc `DemCoDinh`) và mỗi lần có người vào, nên lúc chờ người đã đứng đúng chỗ.
  - `applyZoneBlocks()`: Part tag `ChanKhu` có `Dem` chứa đêm thì bật CanCollide, đêm khác thì tắt. Luôn trong suốt khi vào game.
  - `gatherAtGuardHouse()` dùng spawn của đêm.

## Đã làm trong Studio (cần Ctrl+S nếu chưa lưu)
- Tắt loa 12 (`TatLoa_12`): chỉ dùng Đêm 1 (`Dem = "1"`), không dùng ở Đêm 2 theo GDD v0.7.
- Khoá vòi 17: thêm 4 node `KhoaVoi_17_B1_1…4` ở WC tầng 1 và tầng 2 KTX B2 17 (x 207.44; z -28.42 / -24.62; y 10.6 / 24.6), `Dem = "2"`, `ChonNgauNhien = 3`. ObjectValue `Vat` trỏ đúng vòi ở `Khu2.17_KTX_B2.WC`.
- Hiệu ứng vòi rỉ (nước nhỏ giọt và tiếng `Vat_NuocNho`) cho mọi vòi có task Khoá vòi: 01 (đã có sẵn), 16, 37, 17. Mỗi vòi có tag `ChiaHienThi`, `ChayKhiDangLamNode`, `AmLap = Vat_NuocNho`, Attachment `MiengVoi` kèm ParticleEmitter `NuocNho`. Ở KTX 16, `Vat` của từng node đã trỏ lại đúng vòi gần nhất.
- Bảng giao task: 41 có `Dem = "1"`, căng tin 33 có `Dem = "2"`, bảng 42 có `Dem = ""` (tắt). Bảng 33 đã bật `CanQuery = true` vì khung `KhungBangGiaoCa` phía sau che tia nhìn.
- Spawn: `Workspace.SpawnLocation` (41) có `Dem = "1"`. Thêm `Workspace.SpawnLocation_Dem2` ở căng tin 33 (332, 7.5, 98), `Dem = "2"`.
- Tường chặn khu: `Gameplay.ChanKhu.ChanKhu_Dem2_DocHoiTruong`, Part dọc ở x = 52 (ngay bên phải Hội trường 12), z từ -440 tới 510, cao 100, tag `ChanKhu`, `Dem = "2"`. Đã thử: Đêm 2 không đi sang phía Tây được. Tường cũng chặn quái. Trạm gác 42 nằm phía Tây tường.

## Kết quả chạy thử (Play Solo, 1 người, Đêm 2)
- Bốc 3 task: Dò radio 21, Kiểm kê kho 27, Khoá vòi 17. Spawn ở 33, bảng 33 hiện E.
- `CountByNight[2]` cho 1 người là 4 task, nhưng mới có 3 nhóm hợp lệ nên chỉ bốc được 3 (tối thiểu tự hạ còn 3).

## Còn mở / việc tiếp theo
1. **Sự kiện mất điện (chưa có code).** Map đã có ở trạm 24: `CauDao` (663, 11, -31) và `HopCauChi` (675, 12, -31), tag `EventStation`, `Event = PowerFix`. Còn thiếu:
   - `EventDirector`: hẹn giờ ngẫu nhiên 1h–2h15 hoặc 3h45–4h, loa báo trước 5 giây, cả map tối, sửa trong 3 phút (quá giờ thì nửa map tối tới sáng, quái phát hiện dễ hơn 50%).
   - Đăng ký tương tác cho `EventStation`: 1 người giữ cầu dao, 1 người thay cầu chì (canh nhịp), khoảng 60 giây; chơi 1 người thì tự làm cả hai.
   - Âm loa báo mất điện, âm cúp và âm có điện lại. Đã có `Vat_DienRe` (hộp cầu chì), `Mot_CauDao`, và `LightingService.SetPower(zone, on)`.
2. Thêm task cho Đêm 2 để đủ 4–8 task:
   - Task chính C `SoatHoSo_30` và D `DonPhong_25`: chưa có node, chưa có mẫu.
   - Task thường: đã có node `Dem = 2` cho `TatQuat_16/18/28`, `TatBep_21`, `LauBia_36`, nhưng `TaskDefs` chưa khai báo các mẫu `TatQuat`, `TatBep`, `LauBia`.
3. `KhoaVoi_37` chỉ có 3 node (thiếu B1_2) nên không có ngẫu nhiên.
4. Có chỗ lệch với GDD v0.7: GDD đặt spawn và bảng Đêm 2 ở 42, còn hiện tại dùng 33 theo quyết định của bạn.
5. Commit các thay đổi code khi bạn đã kiểm tra xong.
