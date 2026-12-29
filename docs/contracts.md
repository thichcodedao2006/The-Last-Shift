# Hợp đồng giữa các cụm

Chép từ phần 4 và 5 của tài liệu **Ca Trực Cuối — Technical Architecture** (bản 17/10/2026). Đổi hợp đồng thì sửa cả tài liệu đó và file này trong cùng một Pull Request.

Mỗi cụm công bố 3 thứ: hàm API, signal phát ra và Attribute mình ghi; cụm khác chỉ được dùng 3 thứ đó. Muốn đổi tên hay tham số thì báo người giữ cụm và sửa bảng này trước khi sửa code.

## 4.1. API và signal theo cụm

| Cụm | API công khai (cụm khác gọi) | Signal phát ra |
|---|---|---|
| K1 Nền tảng | `Config`, `Defs` (chỉ đọc) · `Net.OnServer(name, fn)`, `Net.FireClient(name, p, ...)`, `Net.FireAll(name, ...)` · `DebugService.Register(name, fn)` · `DebugDraw.Sphere(group, pos, radius, color?, sec?)`, `Line(group, from, to, color?, sec?)`, `Box(group, cframe, size, color?, sec?)`, `Cone(group, origin, dir, angle, range, color?, sec?)`, `IsOn(group)` · `TelemetryService.Log(event, data)`,`Net.Fire(name, ...)`, `Net.OnClient(name, fn)` (phía client) | — |
| K2 Thế giới | `WorldService.ZoneOf(pos)`, `Tagged(tag)`, `IsSafe(pos)` · `LightingService.IsLit(pos)`, `IsPowered(zone)`, `SetPower(zone, on)`, `Flicker(pos, radius, sec)`, `AddLight(pos, radius, sec)`, `SetRedLights(building, on)` · `DoorService.Close(door)`, `IsClosed(door)`, `Breach(door, sec)`, `Unlock(door)` · `NoiseService.Emit(pos, radius, source)` | `NoiseService.Heard(pos, radius, source)` · `DoorService.Changed(door, state)` · `LightingService.PowerChanged(zone, on)` |
| K3 Người chơi | `InteractionService.Register(tag, spec)` · `MovementService.SetCrawl(p, on)`, `AddSpeed(p, id, mult, sec)`, `AddStamina(p, amount)`, `SetNoSprint(p, reason, on)` · `FlashlightService.IsOn(p)`, `Look(p)`, `Flick(p)`, `Recharge(p)` · `HidingService.IsHidden(p)`, `SpotKind(p)`, `Eject(p)` · `ItemService.Give(p, id)`, `Has(p, id)`, `Consume(p, id)`, `SpawnNight(night)` · `RoleService.Stat(p, name)` | `HidingService.Changed(p, hidden)` · `ItemService.Used(p, id, pos)` · `PingService.Pinged(p, kind, pos)` |
| K4 Luật của đêm | `PlayerState.Get(p)`, `Request(p, state, reason)` · `NightClock.Now()`, `Advance(min)`, `Hold(reason)`, `Release(reason)`, `AddMark(min)`, `LockedMinutes()` · `TaskService.Progress()`, `SkipKeyStep(p, pos, range)` · `SanityService.Change(p, delta, reason)`, `Get(p)` · `KnockdownService.Revive(p, by, how)`, `IsImmune(p)` · `NightDirector.Night()`, `Players()` | `NightClock.HourChanged`, `MarkReached`, `Locked`, `Alarm`, `Dawn` · `TaskService.StepDone`, `TaskDone(taskId, finisher, helpers)` · `EventDirector.Started`, `Ended(id, ok)` (chưa có stub, C4 tuần 11) · `SanityService.Died` · `KnockdownService.Downed`, `Revived` · `PlayerState.Changed(p, old, new)` · `NightDirector.Ended(result)` |
| K5 Quái vật | `MonsterAI.Spawn(kind, zone)`, `SetMode(mode)`, `Stun(monster, sec)` · `Detection.Multiplier(monster, p)` · `ShadeAI.GazeOf(p)` (chưa có stub, D3 tuần 10) · `ScareService.Hold(p, sec)`, `Lunge(p, spot)`, `Release(p)` | `MonsterAI.ChaseStarted(monster, p)`, `ChaseEnded(monster)`, `Caught(monster, p)` |
| K6 Meta & dữ liệu | `DataService.Get(p)`, `AddSalary(p, n, why)`, `AddXP(p, n)`, `Unlock(p, kind, id)`, `MarkNightWon(p, night)` · `PartyService.JoinData(p)`, `ReturnToLobby(players, summary)` · `PayrollService.Compute(result)` | `DataService.Loaded(p)` |
| K7 Trình bày | Không có API phía server; chỉ đọc Attribute và nghe Remote `Fx`, `Announce` | — |

- `MonsterAI.SetMode` nhận 4 chế độ: `Normal`; `Alarm` khi Báo động (săn cả nhóm); `Siren` khi còi Đêm 3 thất bại (kéo về người gần nhất 20 giây); `Suppressed` lúc điểm danh (không có quái). Chỉ `NightClock` và `EventDirector` gọi hàm này.
- Đồ là nơi chạm nhiều cụm nhất: mỗi món khai báo hiệu ứng trong `Defs.Items`, và `ItemService` gọi API công khai của cụm bị tác động: `NoiseService.Emit` cho chai, `LightingService.AddLight` cho pháo sáng, `DoorService.Unlock` cho chìa, `KnockdownService.Revive` cho băng gạc.

### 4.1b. Tham số signal và giá trị trả về

Chốt khi làm stub S.1–S.4, cho những chỗ bảng 4.1 chỉ ghi tên. Người giữ cụm muốn đổi thì sửa bảng này trước.

| Cụm | Signal hoặc hàm | Tham số hoặc giá trị trả về |
|---|---|---|
| K1 | `DebugService.Register(name, fn)` | `fn(p: Player, ...string)`; tham số gõ từ chat luôn là chuỗi |
| K1 | `DebugDraw.Sphere`, `Line`, `Box`, `Cone` | `group: string` là tên nhóm do cụm gọi tự đặt; nhóm đang tắt (mặc định) thì không vẽ. `color: Color3?` mặc định trắng, `sec: number?` mặc định 1. `Cone`: `angle` là góc mở cả nón tính bằng độ, `range` là độ dài cạnh. Chỉ gọi trên server |
| K1 | `DebugDraw.IsOn(group)` | trả về `boolean` |
| K1 | `TelemetryService.Log(event, data)` | `event: string`, `data` là bảng tùy chọn |
| K2 | `WorldService.ZoneOf(pos)` | trả về `number`; 0 là không thuộc khu nào |
| K2 | `WorldService.Tagged(tag)` | trả về danh sách `Instance` |
| K2 | `WorldService.IsSafe(pos)`, `LightingService.IsLit(pos)`, `DoorService.IsClosed(door)` | trả về `boolean` |
| K2 | `DoorService.Changed` | `(door: Instance, state)`; `state` là `"Open"`, `"Closed"` hoặc `"Locked"` |
| K2 | `LightingService.PowerChanged` | `(zone: number, on: boolean)` |
| K3 | `InteractionService.Register(tag, spec)` | `spec` gồm `HoldSeconds`, `MaxDistance` (tùy chọn), `CanUse(p, target)` (tùy chọn), `OnComplete(p, target)`; `Text` là chuỗi hoặc hàm `(target) -> string`, đọc lúc vật được thêm (TaskService dùng để mỗi node hiện chữ của bước); `Minigame(p, target)` (tùy chọn) trả về loại mini game, số giây tối thiểu và tối đa: có loại thì server không đếm giờ mà chờ `MinigameResult`, thả E không huỷ, quá số giây tối đa thì huỷ với lý do `"timeout"`; `ShouldStop(p, target, minigame)` (tùy chọn) được kiểm mỗi frame khi đang giữ, trả về lý do thì huỷ (TaskService trả `"monster"` khi quái vào trong `Config.Task.Minigame.MonsterRadius` stud lúc đang chơi mini game); `OnCancel(p, target, reason)` (tùy chọn) |
| K3 | `MovementService.SetNoSprint(p, reason, on)` | Cấm chạy theo lý do; còn lý do nào thì vẫn cấm. `TaskService` gọi với `"Task:<vật>"` khi người chơi mang vật của bước Deliver có cờ `NoSprint` |
| K3 | `FlashlightService.Look(p)` | trả về `Vector3`, hướng đèn đang chiếu |
| K3 | `HidingService.Changed` | `(p: Player, hidden: boolean)` |
| K3 | `HidingService.SpotKind(p)` | trả về `"Locker"`, `"Bed"`, `"Toilet"`, hoặc nil khi không trốn |
| K3 | `ItemService.Give`, `Has`, `Consume` | trả về `boolean`; `Give` trả `false` khi đã đầy 2 ô |
| K3 | `ItemService.SpawnNight(night)` | `NightDirector` gọi một lần đầu đêm, ngay sau `TaskService.BuildNight`: rải đồ theo `Config.Items.DropByNight`, `DropCountByNight` ở các điểm `ItemSpawn` (bỏ khu an toàn, bỏ điểm `TamTest`), seed in trong Output (`Config.Dev.ItemSeed` để ép) |
| K3 | `ItemService.Used`, `PingService.Pinged` | `(p: Player, id hoặc kind: string, pos: Vector3)` |
| K3 | `MovementService.AddStamina(p, amount)` | `amount` 0–1 theo thanh đầy (nước tăng lực 0,6); còn stamina thì hết khoá chạy |
| K4 | `TaskService.SkipKeyStep(p, pos, range)` | Chìa vạn năng: xong luôn bước `TakesKey` đang mở của task có node bước `NeedsKey` gần `pos` nhất trong `range` stud; người dùng nhận chìa. Trả về `boolean` |
| K3 | `RoleService.Stat(p, name)` | trả về hệ số nhân của nhân vật người đó đang chơi (`Config.Roles`: `MaxSanity`, `RunSpeed`, `StaminaDuration`, `StaminaRefill`, `RestRatio`, `RunNoise`), không ghi thì 1 |
| K4 | `PlayerState.Get(p)` | trả về `Types.PlayerStateName` |
| K4 | `PlayerState.Request(p, state, reason)` | trả về `boolean`; `false` khi chuyển không hợp lệ |
| K4 | `NightClock.HourChanged` | `(hour: number)`, giờ mới 0–6 |
| K4 | `NightClock.MarkReached` | `(minute: number)`, phút game của mốc |
| K4 | `NightClock.Locked`, `Alarm`, `Dawn` | không tham số |
| K4 | `NightClock.Now()`, `LockedMinutes()` | trả về `number`, tính bằng phút game |
| K4 | `TaskService.StepDone` | `(taskId: string, step: number, p: Player)` |
| K4 | `TaskService.TaskDone` | `(taskId: string, finisher: Player, helpers: danh sách Player)` |
| K4 | `TaskService.Progress()` | trả về 3 số: đã xong, tối thiểu, tổng. Tổng là số task bốc theo `Config.Task.QuotaByNight` và `Config.Task.RulesByNight`; tối thiểu theo `Config.Task.MinByNight[đêm][số người]`, tính lại khi có người vào hay rời (đã có task xong thì không tăng). `Config.Dev.TaskCount`, `TasksMinOverride`, `TaskSeed` để ép khi test |
| K4 | `TaskService.StepDone`, `TaskDone` | `taskId` là mã trong ván (`"N1-01"`…), không cố định theo toà; nhóm được bốc in trong Output cùng seed |
| K4 | `TaskService.Active()` | trả về danh sách `{ taskId, building, zone, done }` của task trong ván, để ItemSpawn ưu tiên toà có task và quái tuần tra khu nhiều task |
| K4 | Bốc task đầu đêm | `TaskPicker.Choose(night, seed, nodes)`: đường 41 → các nhóm → 41 lệch quá `Config.Task.Route.ByNight[đêm].Tolerance` so với bộ gốc thì bốc lại seed kế tiếp (tối đa `MaxTries` lần); seed thật và quãng đường in trong Output. `Config.Task.RulesByNight[đêm].Groups` giới hạn nhóm được bốc trong đêm, không phụ thuộc `Dem` trên node |
| K4 | Attribute Builder đặt trên `TaskNode` | Tối thiểu `MauTask`, `Nhom`, `Step`, `Building`, `Zone`, `Dem`; nên có `Phong` (tên phòng hiện trong sổ tay, vd `"Phòng GV 1"`). `HoldGiay`, `Kieu`, `NenGiay`, `NoiseRadius`/`On` không bắt buộc: thiếu thì lấy `Hold`, `Minigame`, `Rhythm`, `Noise` của bước trong `Defs/TaskDefs` |
| K4 | Attribute `TaskId`, `Active`, `Done`, `TienDo` trên `TaskNode` | `TaskService` ghi lúc chạy cho node được bốc; Builder không đặt. `Done` true khi node xong, false khi task lùi bước: Thế giới đọc cùng `MoDauDem` để mở vật đầu đêm và đóng khi xong. `Story` đọc để hiện manh mối cốt truyện cho người đứng gần. `TienDo` 0–100 là tiến độ canh nhịp (node có `NenGiay`) |
| K3 | Tag `ItemPickup` | `ItemService` gắn lúc chạy cho Model đồ nằm trên đất; `Presentation/ItemGlint` đọc để vẽ vệt loáng trắng quét qua món đồ |
| K4 | Tag `TaskStep` | `TaskService` gắn lúc chạy cho `TaskNode` của bước đang mở và đăng ký tag này với `InteractionService`; Builder không gắn tay |
| K4 | `SanityService.Get(p)` | trả về `number` |
| K4 | `SanityService.Died` | `(p: Player)` |
| K4 | `KnockdownService.IsImmune(p)` | trả về `boolean` |
| K4 | `KnockdownService.Downed` | `(p: Player)` |
| K4 | `KnockdownService.Revived` | `(p: Player, by: Player hoặc nil, how: string)`; `by` là nil khi tự đứng dậy |
| K4 | `NightDirector.Night()` | trả về `number` 1–3 |
| K4 | `NightDirector.Players()` | trả về danh sách `Player` thuộc trận này |
| K4 | `NightDirector.Ended` | `(result: Types.NightResult)` |
| K5 | `MonsterAI.Spawn(kind, zone)` | trả về `Model` của con quái, hoặc nil |
| K5 | `MonsterAI.SetMode(mode)` | `mode: Types.MonsterMode` |
| K5 | `Detection.Multiplier(monster, p)` | trả về `number`; 1 là bình thường, không vượt `Config.Monster.DetectionCap` |
| K5 | `ScareService.Hold(p, sec)`, `Lunge(p, spot)`, `Release(p)` | Cảnh hù do cụm khác dàn dựng (`BasketballService`). `Hold` giữ chỗ để cảnh hù khác không chen vào, trả về `false` khi người đó không Alive, đang bị dí hoặc đang có cảnh hù có ma. `Lunge`: ma lao từ `spot: CFrame` vào mặt, chỉ người đó thấy, trừ `Config.Scare.SanityLoss`. `Release` bỏ giữ chỗ |

Kiểu dùng chung giữa các cụm nằm trong `Shared/Types`: `PlayerStateName`, `MonsterMode`, `NightResult`.

## 4.2. Attribute dùng chung

Mỗi Attribute chỉ một cụm ghi; cột "Ai đọc" là nơi cần báo khi đổi tên hay kiểu. Thời điểm lưu bằng giờ server (`workspace:GetServerTimeNow()`) để client tự đếm ngược.

| Đặt trên | Attribute | Giá trị | Cụm ghi | Ai đọc |
|---|---|---|---|---|
| Player | `State` | `Alive`, `Hiding`, `Downed`, `Dead` | Luật của đêm (chỉ `PlayerState`) | Mọi cụm, HUD |
| Player | `Sanity`, `MaxSanity` | số | Luật của đêm | HUD, FX, Quái vật |
| Player | `DownedUntil` | giờ server | Luật của đêm | HUD đếm ngược, viền HELP |
| Player | `Stamina` | 0–1 | Người chơi | HUD, FX |
| Player | `Battery`, `FlashlightOn` | 0–1, true/false | Người chơi | HUD, Quái vật |
| Player | `Item1`, `Item2` | mã đồ hoặc `""` | Người chơi | HUD |
| Player | `Role` | mã role trong `Defs/RoleDefs` (`ThayCung`, `BayCho`, `Takudo`, `VuaSinhTon`), nil nếu chưa chọn | Người chơi (`RoleService`, đọc teleport data); ở place Lobby là Meta (`PadService`) | HUD, Screens |
| Player | `VaiTro` | cùng mã với `Role` | Người chơi (`RoleService`) | `MacDongPhuc` (mặc đồ) |
| Player | `SelfSaveAt` | giờ server Vua Sinh Tồn có lại lượt tự thoát (`Config.SelfSave`), nil nếu chưa dùng lần nào | Người chơi (`KnockdownService`) | `KnockdownService` |
| Player | `InSafeZone` | true/false | Thế giới | HUD, FX, Sanity |
| Player | `NoiseLevel` | 0–3 | Thế giới | HUD (biểu tượng ồn) |
| Player | `ChasedBy`, `ShadeGaze` | mã quái hoặc `""`, 0–1 | Quái vật | Audio, FX, phụ đề (`Story`) |
| Model quái | `AlertUntil` | giờ server lúc hết sững sau khi vừa phát hiện (`Config.Monster.AlertSeconds`), nil khi không sững; ghi trước `AIState = "Chase"` | Quái vật (`MonsterAI`) | Audio (âm đuổi chờ hết sững mới phát) |
| NightState | `Night`, `Clock` | 1–3, phút game 0–360 | Luật của đêm | HUD, Audio, phụ đề (`Story`) |
| NightState | `StartAt` | giờ server đồng hồ đêm bắt đầu chạy, nil khi không chờ (`Config.Night.StartDelaySeconds`, `StartDelayByNight`) | Luật của đêm (`NightDirector`) | HUD đếm ngược, màn mở đầu (`StoryScreen`) |
| NightState | `Locked`, `Alarm` | true/false | Luật của đêm | HUD, Audio, FX |
| NightState | `TasksDone`, `TasksMin`, `TasksTotal` | số | Luật của đêm | HUD |
| `NightState.Tasks/<mã task>` (Configuration, mỗi task một con) | `Title`, `Building`, `Main`, `Order`, `Step`, `StepMax`, `Count`, `CountMax`, `Done` | chữ, mã toà, true/false, số thứ tự, bước HUD hiện, số bước, số vật đã xong/cần của bước đó, true/false | Luật của đêm | HUD (bảng task) |
| `NightState.Tasks/<mã task>`, từng bước (sổ tay nhiệm vụ) | `Kind`; với mỗi bước `i` = 1…`StepMax`: `S<i>Text`, `S<i>Building`, `S<i>Rooms`, `S<i>Count`, `S<i>Max`, `S<i>Done` | `"Chain"` (mở từng bước) hoặc `"Loose"` (mở cùng lúc); chữ của bước, mã toà làm bước đó (bước chung là `"41"`), các phòng cách nhau dấu phẩy (Attribute `Phong` trên node được bốc, `""` nếu node chưa ghi), số vật đã xong, cần, true/false | Luật của đêm | HUD (sổ tay, phím J) |
| NightState | `Event`, `GateOpenUntil` | mã sự kiện, giờ server | Luật của đêm | HUD, Audio |
| NightState | `PowerOut`, `DarkZone` | true/false (có khu mất điện), 0–3 (0 là không) | Thế giới | HUD, FX |
| NightState | `PowerWarnAt`, `PowerFixBy`, `PowerStation`, `PowerFixedAt`, `PowerDead`, `PowerDeadAt` | giờ server, giờ server, "06"/"24", giờ server, true/false, giờ server | Luật của đêm (EventDirector) | HUD, âm, Minimap, Detection |
| NightState | `RollCallBy`, `RollCallCount`, `RollCallTotal`, `RollCallDoneAt` | giờ server hết hạn điểm danh (nil khi không điểm danh), số người đã có ô, số người phải điểm danh, giờ server lúc xong | Luật của đêm (EventDirector) | HUD (`StartNotice`), `RollCallFx`, `Story` (gọi tên "LE HOAI AN") |
| NightState | `Summary` | chuỗi JSON tổng kết đêm (cả nhóm, cúp điện, điểm danh, từng người), ghi lúc hết đêm, nil lúc vào ca | Luật của đêm (`NightSummary`) | Màn tổng kết (`EndTransition`) |
| Player | `RollCallSpot`, `RollCallMissedAt` | số ô đang đứng (nil nếu chưa có), giờ server lúc bị phạt vì không điểm danh | Luật của đêm (EventDirector) | HUD (`StartNotice`), `Story` |
| Ô điểm danh (tag `EventStation`, `Event = "RollCall"`) | `Occupant` | tên người đang đứng ở ô, `""` nếu trống, nil khi không điểm danh | Luật của đêm (EventDirector) | `RollCallFx` (màu vòng) |
| Player | `MoveMode` | `Walk`, `Slow`, `Run`, `Crawl` | Người chơi | Audio (bước chân), HUD |
| Player | `InteractId`, `InteractStart`, `InteractEnd` | mã vật hoặc `""`, giờ server | Người chơi | Prompt giữ E |
| Player | `InteractMinigame` | loại mini game (`"MG1"`…) hoặc `""`; khi có, `InteractEnd` là lúc sớm nhất được báo xong | Người chơi | Controller mini game |
| Player | `TaskCarry` | vật của task đang cầm, cách nhau dấu phẩy (`"ChiaXe"`, `"HoSo"`, `"Chia:<KeyId>"`) hoặc `""` | Luật của đêm | HUD |
| Vật đã đăng ký | `InteractId`, `InteractText`, `InteractRange` và tag `Interactable` | mã, chữ, stud | Người chơi | Prompt giữ E |
| Player (place Lobby) | `PadNight`, `PadCount`, `PadCapacity`, `PadDepartAt` | đêm của ô đang đứng, số người trên ô, sức chứa, giờ server xuất phát (nil khi chưa đếm ngược); cả 4 là nil khi không đứng trên ô | Meta (`PadService`) | HUD lobby (`NoticeController` ẩn nút Quick Join khi đang trên ô) |
| Player (place Lobby) | `PadRoom`, `PadHost`, `PadReady`, `PadDeparting` | số thứ tự ô khi phòng chọn nhân vật đang mở, true nếu là chủ phòng, true khi đã sẵn sàng, true từ lúc chủ phòng bấm Start tới khi rời server; nil khi không ở trong phòng | Meta (`PadService`) | `RoomController`, `TeleportScreen` |
| Ô lên xe trong `Lobby/KhuDem` (BasePart có `Dem`, `SoNguoi`) | `Members`, `Launching` | số người đang đứng, true khi đang chọn nhân vật hoặc xe đang chạy | Meta (`PadService`) | HUD lobby (bảng Quick Join hiện số người chờ) |
| Ô lên xe trong `Lobby/KhuDem` | `Dem`, `SoNguoi`, `CarNumber` | đêm 1–3, sức chứa 1–4, số xe in trên bảng ô | Builder (đặt tay trong place Lobby) | Meta (`PadService`), HUD lobby |
| Player | `CryGirlDone` | true khi đêm nay đã bị bé gái khóc vồ, nil nếu chưa | Quái vật (`CryingGirlService`) | `CryingGirlFx` (không hiện bé nữa) |
| Player (chỉ trên máy người chơi, không lên server) | `LockPins` | số chốt đã ăn trong mini game bẻ khoá, 0–3 | Trình bày (`MinigameUI/Lockpick`) | `TaskScareFx` (gõ cửa dồn dần) |
| Player | `CarryBall` | true khi đang cầm bóng rổ, nil nếu không | Thế giới (`BasketballService`) | `Basketball` (ném, thả), `Items`, `HandPose` |
| Part vô hình tag `CryGirl` (code tự tạo trong Workspace, Builder không gắn) | `Mood`, `Caller` | `"Cry"` hoặc `"Quiet"`; `UserId` người vừa bấm E, nil khi chưa ai bấm | Quái vật (`CryingGirlService`) | `CryingGirlFx` (dựng model, tiếng khóc, câu thoại, cú vồ) |
| Part vô hình tag `BoardScrawl` (code tự tạo trong Workspace, Builder không gắn) | `WriteAt` | giờ server bắt đầu viết chữ | Quái vật (`BoardScareService`) | `BoardScrawlFx` (vẽ chữ "LIGHTS OFF" lên bảng) |
`NightState` là folder trong `ReplicatedStorage`, chứa Attribute của đêm.

## 4.3. Remote

Mọi Remote khai báo trong `Shared/Net/Remotes`; server chỉ nhận gói đúng kiểu và đúng tần suất.

| Remote | Chiều | Dữ liệu | Cụm xử lý | Ghi chú |
|---|---|---|---|---|
| `Interact` | client → server | targetId, `"Begin"` hoặc `"Cancel"` | Người chơi | Server tự đếm thời gian giữ E rồi gọi handler đã đăng ký |
| `MinigameResult` | client → server | targetId, `"Done"` hoặc `"Fail"` | Người chơi | Chỉ nhận khi đang chơi mini game vật đó; `"Done"` đến sớm hơn mốc tối thiểu (trừ `Config.Interaction.MinigameEarlySeconds`) thì bỏ qua |
| `Sprint`, `Crouch`, `Flashlight` | client → server | true/false | Người chơi | |
| `Look` | client → server | LookVector | Người chơi | `UnreliableRemoteEvent`, khoảng 10 lần/giây; không bảo đảm tới nơi hay đúng thứ tự nên chỉ dùng cho hướng nhìn |
| `UseItem`, `DropItem` | client → server | ô 1 hoặc 2 | Người chơi | |
| `BallAction` | client → server | true là ném, false là thả | Thế giới (`BasketballService`) | Chỉ nhận khi đang cầm bóng rổ (`CarryBall`) |
| `Ping` | hai chiều | loại, vị trí | Người chơi | Server gửi lại cho cả nhóm |
| `LobbyAction` | client → server | `ChooseNight`, `ChooseRole`, `Buy`, `Ready` + giá trị | Meta | Chỉ có ở place Lobby |
| `Fx` | server → client | loại, tham số | Trình bày nghe | Luật của đêm, Quái vật gửi: jumpscare, chớp, rung. `"ItemNotice", chữ`: ItemService báo dùng đồ không được, Hotbar hiện trên ô đang chọn. `"CryGirl", anchor`: `CryingGirlService` báo người bấm E đã quay đi, `CryingGirlFx` cho bé vồ (nếu client chưa tự vồ). `"BallBounce", ball, strength` (0–1): `BasketballService` báo bóng rổ vừa chạm đất, `Basketball` phát tiếng. `"BellRing", bell`: `BellService` báo có người bấm chuông kho quân trang, `Bell` phát tiếng tại chuông. `"BellScare"`: `BellService` báo người này bấm chuông đủ số lần, `BellScareFx` chạy cảnh hù 2D. `"TaskScare", cảnh, node`: `TaskScareService` báo người đang làm task gặp cảnh kinh dị gắn với task, `TaskScareFx` dựng cục bộ. `"Sighting", cảnh, CFrame, tham số`: `SightingService` báo người này gặp bóng ma ngẫu nhiên, `SightingFx` dựng cục bộ |
| `Announce` | server → client | khóa chữ, tham số | Trình bày nghe | Loa báo trước 30 phút, dòng nhắc trên HUD |
| `QuickJoin` | client → server | night, size (`0` là nhanh nhất, `1`–`4` là sức chứa ô) | Meta (`PadService`) | Chỉ có ở place Lobby. Server tự kiểm đêm đã mở và không vượt `MAX_OPEN_NIGHT`, chọn ô rồi đưa nhân vật lên ô; `perSecond = 1` |
| `PickRole` | client → server | mã role | Meta (`PadService`) | Chỉ có ở place Lobby. Server kiểm đang ở trong phòng, mã có thật, chưa ai trong phòng chọn; `perSecond = 6` |
| `RoomAction` | client → server | `"Ready"`, `"Unready"`, `"Start"`, `"Leave"` | Meta (`PadService`) | Chỉ có ở place Lobby. `Start` chỉ nhận từ chủ phòng khi mọi người đã sẵn sàng; `perSecond = 6` |
| `LobbyNotice` | server → client | chuỗi thông báo | HUD lobby nghe | Chỉ có ở place Lobby. Có trong code từ trước nhưng chưa ghi vào bảng; `perSecond = 0` |
Định dạng khai báo:

```lua
-- Shared/Net/Remotes
return {
	Interact = { kind = "RemoteEvent", args = { "string", "string" }, perSecond = 10 }, -- targetId, "Begin" | "Cancel"
	Sprint = { kind = "RemoteEvent", args = { "boolean" }, perSecond = 10 },
	Look = { kind = "UnreliableRemoteEvent", args = { "Vector3" }, perSecond = 12 }, -- khoảng 10 lần/giây
	UseItem = { kind = "RemoteEvent", args = { "number" }, perSecond = 4 }, -- ô 1 hoặc 2
}
-- Server: Net.OnServer("UseItem", function(player, slot) ... end)
-- Net tự bỏ gói sai kiểu hoặc vượt perSecond trước khi gọi hàm.
```

- Remote chiều server → client (`Fx`, `Announce`) khai báo `perSecond = 0`: client gửi lên đều bị bỏ.
- Net chỉ kiểm tra số lượng, kiểu, số hữu hạn và độ dài chuỗi (tối đa 200 ký tự). Giá trị hợp lệ (`"Begin"` hay `"Cancel"`, ô 1 hay 2) do handler tự kiểm tra.

## 4.4. Dữ liệu lưu

Chỉ `DataService` đọc và ghi DataStore, qua ProfileStore; cụm khác gọi API của `DataService`. Teleport data chỉ gồm số đêm, role từng người và mã party; lương, đồ, XP luôn đọc lại từ DataStore vì client đọc được teleport data.

## 5. Luồng chính

Chỉ module `PlayerState` (cụm Luật của đêm) ghi Attribute `State`; cụm khác xin đổi bằng `PlayerState.Request`, và lời xin bị từ chối (trả về `false`) nếu chuyển không hợp lệ, ví dụ đang nằm bò mà xin vào tủ. Nhờ vậy trốn tủ, nằm bò và chết không bao giờ ghi đè lên nhau.

### Hoàn thành một bước task

1. Client giữ E ở TaskNode và gửi `Interact(targetId, "Begin")`.
2. `InteractionService` kiểm tra khoảng cách và State là `Alive`, rồi tự đếm thời gian giữ: số giây trong `Defs` nhân hệ số `RoleService.Stat(p, "TaskHoldTime")` (hiện chưa nhân vật nào có chỉ số này nên luôn là 1).
3. Hết thời gian, `InteractionService` gọi handler mà `TaskService` đã đăng ký; `TaskService` ghi bước xong, bước ồn thì gọi `NoiseService.Emit(pos, step.Noise, "task")` (bán kính lấy từ `Defs`, mặc định `Config.Noise.TaskStep`).
4. Bước cuối của task: `TaskService` phát `TaskDone(taskId, finisher, helpers)` và cập nhật `TasksDone`.
5. `SanityService` nghe `TaskDone` (+15 người làm bước cuối, +5 người giúp); `NightClock` nghe `TaskDone` (+18 phút, dừng ở mốc sự kiện theo luật GDD 4.5).
6. HUD thấy `TasksDone`, `Clock`, `Sanity` đổi và tự vẽ lại.

### Bị quái bắt

1. `MonsterAI` không bắt người đang nằm bò, đang miễn nhiễm (`KnockdownService.IsImmune`) hoặc đang trong tủ; bắt được thì phát `Caught(monster, p)`.
2. `KnockdownService` nghe `Caught`. Người đó là Vua Sinh Tồn còn lượt (`SelfSaveAt`) thì tự thoát, 5 giây miễn nhiễm, 8 phút sau mới có lại lượt. Cầm pháo chuột thì `ItemService.Consume`, `MonsterAI.Stun(monster, 5)` và sanity −10; nếu không thì `PlayerState.Request(p, "Downed")` và ghi `DownedUntil`.
3. Lúc gục: sanity mất ngay 10/15 theo đêm (chừa lại ít nhất 5), rồi −1 mỗi 2 giây (`Config.Knockdown`), `MovementService.SetCrawl(p, true)`, client vẽ viền HELP từ `State`.
4. Đồng đội giữ E 3 giây (handler `KnockdownService` đăng ký với `InteractionService`) hoặc dùng băng gạc thì `Revive`, kèm 5 giây miễn nhiễm; quái rời đi tuần hướng khác.
5. Hết 15/20/30/30 giây theo số người chưa chết 1–4 thì tự đứng dậy; sanity về 0 lúc nào thì `PlayerState` chuyển `Dead` và client sang xem đồng đội.

### Hết đêm

1. `NightClock` phát `Dawn` lúc 6h; `NightDirector` mở cổng 90 giây và ghi `GateOpenUntil`.
2. Hết 90 giây, `NightDirector` xét thắng thua theo GDD 2.2 (trường hợp không ai về kịp vẫn chờ Design chốt, đừng tự quyết) rồi phát `Ended(result)`.
3. `PayrollService` tính lương từng người; `DataService` cộng lương, XP, lore, đánh dấu đêm thắng rồi lưu.
4. `PartyService` teleport cả nhóm về Lobby kèm tóm tắt; Lobby mở màn tổng kết.