# World Contract — Ca Trực Cuối (v0.1)

Oct 28, 2026 · @Võ Phước Thành

## Mục đích và phạm vi

World Contract là **danh sách tag và Attribute mà Builder gắn lên map** để code nhận ra từng thứ trong GDD: khu, chỗ trốn, cửa, chỗ làm task, trạm sự kiện, máy cà phê… Code chỉ tìm vật theo tag, không theo tên hay thư mục, nên map đổi tên hay sắp xếp lại vẫn không làm hỏng game.

| Ai | Dùng tài liệu này để |
| --- | --- |
| **Builder** | Biết phải gắn tag gì, ở tòa nào, bao nhiêu cái (mục "Gắn ở đâu theo GDD") |
| **Design** | Kiểm tra map có đủ thứ cho luật chơi; trả lời các câu hỏi cuối tài liệu |
| **Scripter** | Đọc đúng tên tag, Attribute khi viết code |

- **Trạng thái: v0.1, chờ Scripter 2 (người giữ A3, cụm K2) duyệt.** Sau khi chốt, đổi tên tag hay Attribute phải báo cả nhóm.
- Nguồn: GDD v0.5 (mục 4, 5), Roadmap dòng A3, hợp đồng giữa các cụm (`docs/contracts.md`). Tag không có trong Roadmap A3 được đánh dấu **(đề xuất thêm)**.
- Hạn theo Roadmap: chốt danh sách tag trong Pre-production; Builder gắn tag 3 khu trước mốc Prototype 17/11.

## Quy tắc chung

1. **Tag nói "vật này là gì", Attribute nói "chi tiết của nó".** Mỗi loại vật một tag; phân biệt biến thể bằng Attribute (ví dụ `HidingSpot` + `Kind = "Locker"`), không tạo tag riêng cho từng biến thể.
2. **Tên tag và Attribute viết PascalCase tiếng Anh**, không dấu, không khoảng trắng. Gõ sai một chữ thì code không nhận và cũng không báo lỗi.
3. **Mã tòa và điểm là chuỗi theo sơ đồ map v4**, giữ số 0 ở đầu: `Building = "02"`, `"16"`, `"41"`. Khu là số: `Zone = 1 | 2 | 3`.
4. **Gắn lên gì:**
   - Vật nhiều phần (cửa, tủ, máy cà phê): gắn lên **Model**, và Model **phải có `PrimaryPart`** (code lấy vị trí từ đó).
   - Vùng (khu, khu an toàn, vùng sáng): một **Part khối hộp vô hình** phủ vùng đó: `Anchored`, `Transparency = 1`, `CanCollide`, `CanTouch`, `CanQuery` đều tắt.
   - Điểm (điểm tuần tra, chỗ rới đồ): một **Part nhỏ vô hình** (1×1×1) cùng các cờ trên.
5. **Vùng và điểm vô hình để riêng** trong `Workspace/CaTrucCuoi/Gameplay/<Loại>` (ví dụ `Gameplay/Zone`, `Gameplay/PatrolZone`), tách khỏi phần hình ảnh của map. Code không đọc theo thư mục, chỉ để Builder dễ quản lý.
6. **Một vật chỉ có tối đa một tag tương tác giữ E** (`TaskNode`, `HidingSpot`, `Door`, `CoffeeMachine`, `ItemSpawn`…). `InteractionService` hiện bỏ qua tag thứ hai và in cảnh báo.
7. **Tag `Interactable`, `TaskStep` và Attribute `InteractId`, `InteractText`, `InteractRange` do code tự gắn.** Builder không gắn tay. `TaskStep` là `TaskNode` của bước task đang mở.
8. **Attribute Builder đặt là giá trị ban đầu.** Trạng thái lúc chơi (cửa đang mở, đèn đang tắt) do service của cụm K2 ghi, không ghi đè lên Attribute của Builder.

## Bảng tag

Cột "Attribute" là thứ Builder đặt; *in nghiêng* là không bắt buộc. Cột "Đọc bởi" là service cần báo khi đổi tên hay kiểu.

### Vùng và khu

| Tag | Gắn lên | Attribute | Đọc bởi | Ghi chú (GDD) |
| --- | --- | --- | --- | --- |
| `Zone` | Part khối vô hình phủ cả khu | `ZoneId`: 1, 2, 3 | `WorldService.ZoneOf`, quyết định Guard tuần khu nào, `DarkZone` khi mất điện | Khu 1 cột A–F, khu 2 F–M, khu 3 M–P (4.4). Một khu có thể gồm nhiều khối |
| `SafeZone` | Part khối vô hình phủ khu an toàn | `SafeZoneId`: `"41"`, `"42"`, `"33"` · `Exit`: true/false | `WorldService.IsSafe`, Sanity (hồi tới 70), quái (không vào), `NightDirector` (về lúc 6h) | `Exit = true` cho 2 nhà bảo vệ 41, 42; Căn tin 33 là `false` (cần Design xác nhận) |
| `Building` **(đề xuất thêm)** | Part khối vô hình phủ trong lòng một tòa | `BuildingId`: `"16"` · `Zone` | `LightingService.SetRedLights(building)`, Intruder (lảng vảng trong tòa), TaskDefs `Building` | Cần để code biết "điểm này thuộc tòa nào" |
| `LightZone` | Part khối vô hình phủ chỗ được tính là sáng | `Zone` | `LightingService.IsLit` → Sanity (–1 mỗi 25 giây ở chỗ tối), Shade (tránh sáng) | Vùng sáng logic tách khỏi đèn hiển thị (Roadmap C5). Đường chính sáng; ngõ, trong tòa tối (4.9) |

### Quái vật

| Tag | Gắn lên | Attribute | Đọc bởi | Ghi chú |
| --- | --- | --- | --- | --- |
| `PatrolZone` | Part nhỏ vô hình, mỗi cái là một điểm trên tuyến tuần | `Zone` · `Route`: tên tuyến · `Order`: 1, 2, 3… | `GuardAI` | Guard đi lần lượt theo `Order` trong cùng `Route`. GDD 9 nhắc folder `Gameplay/PatrolZones` cũ |
| `DarkNode` | Part nhỏ vô hình ở chỗ tối | `Zone` · *`Building`* | `ShadeAI` | Chỗ Shade có thể hiện (4.10) |

### Người chơi tương tác

| Tag | Gắn lên | Attribute | Đọc bởi | Ghi chú |
| --- | --- | --- | --- | --- |
| `TaskNode` | Part ẩn trên vật làm bước task, ObjectValue `Vat` trỏ vật thật | `MauTask` (mẫu trong `Defs.Tasks`) · `Nhom` (nhóm ứng viên, ví dụ `"KhoaVoi_37"`; `"*"` là bước chung ở 41) · `Dem` (`"1,2,3"`) · `Step` · `ItemIndex` · `Kieu` · `Building` · `Zone` · *`HoldGiay`*, *`NenGiay`*, *`ChonNgauNhien`*, *`KeyId`*, *`On`*, *`NoiseRadius`*, *`ActionText`*, *`MoDauDem`* · *`AmBatDau`*, *`AmKhiXong`* | `TaskPicker`, `TaskService`; âm: `PlayerAudio` | Theo Kế hoạch random task (03/11): đầu đêm server bốc nhóm theo seed; node được bốc mang `TaskId`, `Active` (server ghi lúc chạy). Tên node `<MauTask>_<toà>_B<bước>_<thứ tự>`. Âm (14/12): `AmBatDau` = id trong `AudioDefs.Sounds`, phát 3D tại node khi bắt đầu giữ E (`""` = im); `AmKhiXong` = id phát 3D tại node khi bước xong (`Done` = true), âm có `Looping` thì giữ tới hết đêm (ví dụ máy phát Đêm 2). Khác `AmXong` (boolean, bật tắt tiếng "ting" 2D khi giữ E xong) |
| `HidingSpot` | Model của **cả chỗ trốn** (cả tủ, cả buồng vệ sinh, giường), không gắn lên đồ vật bên trong. `PrimaryPart` là Part vô hình `HidePoint` ở chỗ người chơi nấp | `Kind`: `"Locker"`, `"Bed"`, `"Toilet"` | `HidingService` (`SpotKind`), quái (lục 6 giây trừ tủ) | Khoảng 15–20 m một chỗ; mỗi tòa có task ít nhất 2 chỗ (4.9, 5.1). Cách dựng: mục "Dựng chỗ trốn" |
| `Door` | Model cánh cửa, `PrimaryPart` là cánh | `Locked`: true/false · `Building` · `Kieu`: `"Mo"` (bản lề) hoặc `"Keo"` (cửa kéo) · cửa kéo: *`HuongKeo`* (Vector3), *`DoDaiKeo`* (stud), `TrangThai` (`"Mo"`/`"Dong"` lúc trong Studio); `HuongKeo`, `DoDaiKeo` đặt trên Model hoặc trên từng cánh, cánh thắng Model (14/12, cửa 2 cánh kéo ngược chiều như `CuaKho_Bac` kho 27) | `DoorService`, quái (mở 2 giây, Intruder phá 6 giây) | Cửa khóa chỉ có ở tòa có sự kiện dí (4.9). Trạng thái lúc chơi do `DoorService` quản |
| `Window` | Part kính cửa sổ **tầng 1** | `Building` | `DoorService`, `IntruderAI` | Intruder phá trong 3 giây, kính vỡ nghe 60 stud; người chơi không chui qua |
| `CoffeeMachine` | Model máy cà phê | — | `SanityService` (+10, mỗi máy mỗi người 1 lần/đêm) | Khoảng 8 máy: nhà ăn, căn tin, văn phòng, các chòi (4.11) |
| `ItemSpawn` | Part nhỏ vô hình, chỗ đồ có thể rới | `Building` · *`Zone`* | `ItemService` | Khoảng 1 món mỗi 4 task trong tòa, ngẫu nhiên (4.11) |
| `LoreSpawn` | Part hoặc Model vật lore | `LoreId`: duy nhất | `CampaignService` | 4 khu bí mật: 04, 06, 39, 35 (5.3) |

### Sự kiện

| Tag | Gắn lên | Attribute | Đọc bởi | Ghi chú |
| --- | --- | --- | --- | --- |
| `EventStation` | Part/Model chỗ làm sự kiện | `Event`: `"PowerFix"`, `"RollCall"`, `"Siren"` · `Role` | `EventDirector` | Trạm điện 24: `Role = "Breaker"` (giữ cầu dao) và `"Fuse"` (thay cầu chì). Quảng trường 13: `Role = "Slot"` cho từng ô hàng ngũ. Nhà kho lớn 27: `Role = "HoldDoor"` cho 2 cửa (4.5) |

### Ánh sáng

**Đèn không mang tag nào thì code không bao giờ đụng tới**: luôn sáng như lúc dựng map. Chỉ đèn có tag mới tắt khi cúp điện, chập chờn khi Shade đi qua hay chuyển đỏ. Gắn tag lên **Part hoặc Model của bóng đèn** (thứ chứa `PointLight`/`SpotLight`/`SurfaceLight` và phần bóng Neon), không gắn lên chính đối tượng Light: code tắt mọi Light bên trong và làm tối phần Neon.

| Tag | Gắn lên | Attribute | Hành vi | GDD |
| --- | --- | --- | --- | --- |
| `PowerGrid` | Đèn dùng điện lưới: đèn đường, đèn trong tòa, đèn chòi | *`Zone`* (bỏ trống thì code tự tính theo vị trí) · *`Building`* | Tắt cả map khi mất điện, sáng lại khi sửa xong · tắt tới sáng nếu thuộc khu bị cúp vĩnh viễn (`DarkZone`) · chập chờn rồi tắt khi Shade đi qua · đỏ chập chờn khi tòa (`Building`) có Intruder | 4.5, 4.9, 4.10, 6.2 |
| `FlickerLight` | Đèn hỏng muốn tự chập chờn suốt đêm (hành lang, nhà hoang, chòi) | — | Chớp tắt ngẫu nhiên liên tục để tạo không khí; không ảnh hưởng luật chơi. Gắn kèm `PowerGrid` thì mất điện vẫn tắt hẳn | 6.2 |

Mất điện thì mọi `LightZone` (vùng sáng logic) cũng tính là tối, vì đường chính tắt đèn.

Không gắn tag:

- **Đèn hiên ấm ở khu an toàn 41, 42, 33**: GDD ghi "không bao giờ chớp", nên không gắn `PowerGrid` (còn chờ chốt có tắt khi mất điện không).
- Đèn trang trí muốn luôn sáng (biển hiệu, đèn bàn thờ).
- Đèn pin, pháo sáng: code tự tạo lúc chơi.

### Attribute trên Workspace

| Attribute | Kiểu | Đọc bởi | Ghi chú |
| --- | --- | --- | --- |
| `DemCoDinh` | number | `NightDirector` | Place chỉ dùng cho một đêm (14/12: `demo_02` = 2). Thắng teleport data và `Config.Dev.Night`. Place chơi thật để trống |

## Dựng chỗ trốn

Code đặt nhân vật vào đúng vị trí và hướng của `PrimaryPart`, và tự mở/đóng cửa nếu chỗ trốn có cửa. Làm cho từng chỗ trốn:

1. **Gom thành một Model**: chọn mọi phần của chỗ trốn (tủ và cánh tủ; bồn cầu và cửa buồng; giường) → Ctrl+G. Tag gắn lên Model này, **không** gắn lên đồ vật bên trong.
2. **Thêm `HidePoint` (khuyến nghị)**: Part 1×1×1 đặt ở chỗ người chơi đứng/nằm, cao ngang hông nhân vật, **mặt trước quay về phía cửa hoặc khe nhìn**. `Anchored` bật, `Transparency = 1`, tắt `CanCollide`, `CanTouch`, `CanQuery`. Đặt làm `PrimaryPart` của Model. Code đặt nhân vật theo cả vị trí lẫn hướng của `PrimaryPart`. Nếu `PrimaryPart` hiện có đã nằm đúng chỗ người chơi đứng và quay đúng hướng (thử trong game thấy không bị lọt vào đồ vật, như các tủ đã dựng) thì không cần thay.
3. **Cửa (tủ, buồng vệ sinh)**: đổi tên cánh cửa thành `Door1` (hai cánh thì thêm `Door2`). Cánh cửa là Part hoặc Model đều được, là con trực tiếp của Model chỗ trốn. **Luôn dựng cửa ở thế đóng** (code lấy thế này làm mốc; cửa buồng vệ sinh sẽ được game tự mở sẵn lúc chơi).
4. **Bản lề**: chọn từng cánh → tab Model → **Edit Pivot** → dời pivot ra **mép cửa có bản lề**. Không cần chọn chiều mở: code tự mở ra phía xa `HidePoint`.
5. **Cánh cửa không mang tag `Door`**: cửa chỗ trốn do `HidingService` điều khiển, không phải `DoorService`.
6. **Gắn tag và Attribute**: tag `HidingSpot`, `Kind` đúng loại, `Building` nếu có. Gỡ tag cũ trên đồ vật bên trong nếu đã lỡ gắn.
7. **Kiểm tra**: chạy `require(game.ServerScriptService.Tools.WorldCheck)()` trong Command Bar và sửa hết lỗi của `HidingSpot`.

| Loại | Có cửa | Ghi chú |
| --- | --- | --- |
| `Locker` | Bắt buộc `Door1` (và `Door2` nếu tủ hai cánh) | Ở tối đa 60 giây; khuất khi cửa đóng xong |
| `Toilet` | Bắt buộc `Door1` (cửa buồng) | Dựng cửa ở thế **đóng**; lúc chơi game tự mở sẵn, chỉ đóng khi có người trốn. Khuất khi cửa đóng xong |
| `Bed` | Không | `HidePoint` **nằm ngang** sát sàn dưới gầm giường (xoay 90° để nhân vật nằm sấp), **đầu nhân vật hướng ra mép giường** để nhìn ra ngoài; để `HidePoint` đứng thẳng thì nhân vật đứng xuyên qua mặt giường. Thử trong game rồi chỉnh góc xoay. Khuất ngay |

## Gắn ở đâu theo GDD

Số tòa theo sơ đồ map v4 (GDD 4.4, 5). Task từng đêm chưa có danh sách, nên `TaskNode` chưa gắn được; các tag còn lại gắn ngay được.

### Theo khu

| Khu (`ZoneId`) | Phạm vi | Tòa vào được (`Building`) | Chòi, ngoài trời | `SafeZone` | `EventStation` | `LoreSpawn` |
| --- | --- | --- | --- | --- | --- | --- |
| 1 · Tây | Cột A–F | 01, 02, 07, 10 | Chòi 03, 09, 15, 23b, 37 · ngoài trời 05, 08, 13, 38, 40, 43, 44 | 41 Nhà bảo vệ cổng chính (`Exit`) | 13 Quảng trường — điểm danh Đêm 2 | 04 Bãi xe tăng · 06 Nhà hoang · 35 Bãi đất ven hồ · 39 Khu hào |
| 2 · Trung tâm | Cột F–M | 11, 12, 16, 17, 18, 21 · nhà tập trung học 22 | Ngoài trời 14, 19, 20, bãi trống cũ | 42 Trạm gác (`Exit`) · 33 Căn tin Bờ Hồ | — | — |
| 3 · Đông Nam | Cột M–P | 24, 25, 27, 28, 30, 31, 32 · nhà tập trung học 23, 29 | Ngoài trời 26, 36 | — | 24 Trạm điện — mất điện mọi đêm · 27 Nhà kho lớn — còi Đêm 3 | — |

Tòa 2 tầng (16, 17, 18, 25, 28) gắn tag cho cả 2 tầng; tầng 3 khóa, không gắn (5.1). Tòa 06 và phòng nghỉ sân bóng 05 chưa làm rỗng.

### Số lượng và luật đặt (từ GDD)

| Tag | Bao nhiêu, ở đâu | GDD |
| --- | --- | --- |
| `HidingSpot` | Khoảng 15–20 m một chỗ; mỗi tòa có task **ít nhất 2 chỗ**. Tủ sắt (`Locker`) là chỗ an toàn duy nhất | 4.9, 5.1 |
| `Door` | Mỗi tòa có task **ít nhất 2 lối ra** để chạy vòng. `Locked = true` chỉ ở tòa có sự kiện dí: Giảng đường lớn, Dãy nhà Tây (01) | 4.9, 5.1 |
| `Window` | Cửa sổ **tầng 1** của các tòa có task (Intruder phá để đi tắt từ Đêm 2) | 4.9, 4.10 |
| `CoffeeMachine` | Khoảng **8 máy**: nhà ăn 21, căn tin 33, văn phòng, các chòi | 4.11 |
| `SafeZone` | 3 chỗ: 41, 42, 33. Quái không vào, hồi sanity tới 70 | 5.3 |
| `LightZone` | Đường chính. Ngõ hẻm và trong tòa **không** gắn (là chỗ tối) | 4.9 |
| `PowerGrid`, `FlickerLight` | `PowerGrid` cho mọi đèn đường, đèn trong tòa và chòi (trừ đèn hiên khu an toàn) · `FlickerLight` cho vài đèn hỏng ở chỗ cần không khí | 4.5, 6.2 |
| `EventStation` | 24: 1 cầu dao + 1 chỗ thay cầu chì · 13: các ô hàng ngũ · 27: 2 cửa cần giữ 20 giây | 4.5 |
| `LoreSpawn` | 4 khu bí mật 04, 06, 39, 35; 4 loại vật: sổ trực, băng cassette, thư sinh viên, bảng phân công trung đội | 3.3, 5.3 |
| `PatrolZone` | Tuyến đi ngang các tòa có task, ưu tiên đường nhanh nhất phủ hết khu; mỗi khu ít nhất 1 tuyến (Guard chỉ tuần khu có task) | 4.4, 4.10 |
| `DarkNode` | Rải trong ngõ và trong tòa tối cả 3 khu (Shade ở chỗ tối) | 4.10 |
| `ItemSpawn` | Trong các tòa có task; đồ rơi ít (khoảng 1 món mỗi 4 task) | 4.11 |

### Thứ tự ưu tiên

1. **Cho Prototype 17/11:** `Zone`, `SafeZone` (41), `PatrolZone` khu 1, `HidingSpot` và `Door` ở các tòa khu 1, `LightZone`, `EventStation` 24 (mất điện Đêm 1). Đêm 1 có 3 task + 1 ngoài trời ở khu 1 (4.4).
2. **Cho Alpha 08/12:** phần còn lại của 3 khu, `Window`, `CoffeeMachine`, `LoreSpawn`, `EventStation` 13 và 27, `ItemSpawn`.
3. **Khi Design chốt task từng đêm:** `TaskNode`.

## Hiện trạng map và code

Đọc từ bản sao riêng "Thanh\_map clone" (có thể cũ hơn map chung) và nhánh `main`.

- **Map chưa có tag nào trong bảng trên.** Các tag đang có đều đến từ asset tải về hoặc plugin: `BuildingEntrance` (2), `SecretHatch` (6), `ZombieFriend` (2), `SoldierEnemy` (2), `_BrushtoolBrushed` (79) và các tag `Assistant:…`. Nên dọn để không lẫn với tag thật.
- **Không có folder `Gameplay/PatrolZones`** mà GDD mục 9 nhắc tới.
- **Map đã chia thư mục theo khu và số tòa**: `CaTrucCuoi/Khu1`, `Khu2`, `Khu3`, `GreyBox/Khu1`, với tên như `41_NoiThat`, `42_TramGac`, `24_TramDien`, `27_NhaKho`. Tiện cho việc gắn tag hàng loạt bằng script, nhưng code vẫn không được dựa vào tên thư mục.
- **Code đang có:**
  - `InteractionService` dùng tag `Interactable` và Attribute `InteractId`, `InteractText`, `InteractRange` (đã có trong hợp đồng 4.2). Mỗi vật chỉ nhận một tag tương tác.
  - `Defs/TaskDefs` đang tìm bước task theo **tên** (`Node = "PhongTruc_Chia"`) và theo tag riêng từng tòa (`Tag = "CuaSo_02"`). Cần đổi sang `NodeId` và `Group` của `TaskNode` khi contract chốt.
  - `WorldService` mới là stub: `ZoneOf` luôn trả 0, `IsSafe` luôn trả `false`.

## Quy trình gắn tag và kiểm tra

1. **Gắn tag trên map chung**, không gắn trên bản sao riêng: tag nằm trong place, không vào Git, nên gắn ở bản sao thì phải gắn lại.
2. **Gắn tay:** chọn vật → Properties → mục **Tags** → bấm **+**, gõ đúng tên tag; thêm Attribute ở mục **Attributes** ngay dưới.
3. **Gắn hàng loạt:** với loại có nhiều vật giống nhau (tủ sắt, cửa sổ, đèn đường), viết một đoạn script chọn vật theo quy tắc rõ ràng rồi chạy trong Command Bar. Đọc script trước khi chạy; chạy lại được nếu map đổi.
4. **Sau khi gắn, lưu place** (Team Create tự lưu) và báo Scripter 2.
5. **Kiểm tra nhanh** trong Command Bar — đếm số vật mỗi tag:

```lua
for _, t in {"Zone","SafeZone","Building","LightZone","PatrolZone","DarkNode","TaskNode","HidingSpot","Door","Window","CoffeeMachine","ItemSpawn","LoreSpawn","EventStation","PowerGrid","FlickerLight"} do print(t, #game:GetService("CollectionService"):GetTagged(t)) end
```

6. **Đề xuất cho code** (chưa làm): lệnh `/debug world` báo vật thiếu Attribute bắt buộc, Model thiếu `PrimaryPart`, `NodeId` trùng; và nhóm vẽ `/debug draw world on` để nhìn thấy các vùng vô hình (Zone, SafeZone, LightZone) bằng `DebugDraw`.

## Câu hỏi cần chốt

| # | Câu hỏi | Ai chốt | Ảnh hưởng |
| --- | --- | --- | --- |
| 1 | Thêm tag `Building` (ngoài Roadmap A3) có được không? | Scripter 2 | `SetRedLights`, cúp điện theo khu, Intruder |
| 2 | `PatrolZone` là điểm tuyến (`Route` + `Order`) hay vùng cho Guard tự đi ngẫu nhiên? Tên có nên đổi thành `PatrolPoint`? | Scripter 2, người làm quái | `GuardAI` |
| 3 | Căn tin 33 có phải chỗ kết thúc đêm lúc 6h không (`Exit`)? GDD ghi "về nhà bảo vệ gần nhất" | Design | `NightDirector` |
| 4 | Cửa cần điểm bản lề (Attachment `Hinge`) để code xoay mở, hay chỉ ẩn/hiện cánh? | Scripter 2 | `DoorService`, Builder phải thêm gì vào Model cửa |
| 5 | Chỗ spawn Đêm 2–3 ở đâu, có cần tag `NightSpawn` với `Night` không? GDD ghi "chốt sau" | Design | `NightDirector` |
| 6 | Vùng đứng điểm danh (quảng trường 13) là một khối chung hay từng ô hàng ngũ (`Role = "Slot"`)? | Design, người làm sự kiện | `EventDirector` |
| 7 | Danh sách task đủ 3 đêm chưa có (câu hỏi 2 của Roadmap), nên chưa biết cần đặt bao nhiêu `TaskNode` ở tòa nào | Design | Builder, `TaskService` |
| 8 | Thuộc tính vật lý của vùng vô hình: có cần `CanQuery = true` để code dùng `GetPartsInPart` / raycast vào vùng không? | Scripter 2 | Cách `WorldService` kiểm tra "điểm này ở khu nào" |
| 9 | Đèn hiên khu an toàn (41, 42, 33) có tắt khi mất điện không? GDD 6.2 ghi "không bao giờ chớp", Roadmap C5 ghi "mất điện tắt cả map" | Design | Có gắn PowerGrid cho đèn khu an toàn không |
| 10 | Tòa có Intruder: đổi chính đèn phòng sang đỏ, hay Builder đặt đèn đỏ riêng trong tòa? | Scripter 2, Builder | LightingService.SetRedLights, số đèn Builder phải đặt |
| 11 | Đèn nào được phép đổ bóng (Shadows)? Nhiều đèn đổ bóng cùng lúc sẽ nặng máy khi map dùng LightingStyle Realistic | Builder, trưởng nhóm | Hiệu năng (G2) |
