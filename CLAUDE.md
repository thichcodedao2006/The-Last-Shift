# Ca Trực Cuối (The Last Shift): hướng dẫn cho Claude Code

Game kinh dị co-op trên Roblox, 1–4 người, 3 đêm. Code viết bằng Luau trong `src/`, Rojo đồng bộ một chiều từ file sang Roblox Studio. Map và model nằm trong place trên Roblox, không có trong repo.

Trả lời người dùng bằng tiếng Việt. Tên biến, hàm, file và commit message viết bằng tiếng Anh.

## Lệnh

- `rojo sourcemap default.project.json --output sourcemap.json`: tạo lại sourcemap cho luau-lsp sau khi thêm hoặc đổi tên file.
- `selene src`: lint. `stylua src`: format (`stylua --check src` để chỉ kiểm tra). Hai công cụ này cài qua `rokit install`; máy chưa có thì bỏ qua.
- Không tự chạy `rojo serve`: lệnh này chạy mãi và người dùng đã tự chạy trong terminal riêng.
- Chưa có test tự động. Muốn thử thì nhờ người dùng Stop, Play lại trong Studio và dán Output.

## Rojo: file trong repo nằm ở đâu trong Studio

| Repo | Studio |
|---|---|
| `src/server/Main.server.lua` | `ServerScriptService.Main` |
| `src/server/Services/` | `ServerScriptService.Services` |
| `src/client/Main.client.lua` | `StarterPlayer.StarterPlayerScripts.Main` |
| `src/client/Controllers/` | `StarterPlayer.StarterPlayerScripts.Controllers` |
| `src/shared/` | `ReplicatedStorage.Shared` |

- `.server.lua` thành Script, `.client.lua` thành LocalScript, các file `.lua` khác thành ModuleScript. Thư mục có `init.lua` thành ModuleScript mang tên thư mục, các file còn lại trong đó là con của nó.
- Lúc chạy, nội dung StarterPlayerScripts được chép vào `Players.<tên>.PlayerScripts`, nên lỗi phía client hiện đường dẫn bắt đầu bằng `Players.<tên>.PlayerScripts`.
- Rojo xoá mọi thứ trong `Services`, `Shared`, `Controllers` mà không có trong repo. Không bảo người dùng tạo Instance thủ công trong các thư mục đó.
- `default.project.json` là place Night. Place Lobby sẽ có project file riêng sau.

## Kiến trúc

Server quyết định mọi trạng thái; client chỉ gửi ý định qua Remote và hiển thị trạng thái đọc từ Attribute.

`Main` (cả server lẫn client) require mọi ModuleScript nằm dưới `Services` (hay `Controllers`), gọi `Init(services)` của tất cả rồi mới `Start()`. Thêm file vào đúng thư mục là được nạp, không phải đăng ký. Hệ quả:

- Tên module phải duy nhất trong toàn bộ `Services` (và trong `Controllers`), vì Main lưu theo tên.
- Mỗi service là một file. Đừng tách service thành thư mục có `init.lua`, vì Main sẽ require cả các module con như service riêng.

Code chia thành 7 cụm, mỗi cụm một thư mục và một người giữ:

| Cụm | Thư mục | Module chính |
|---|---|---|
| K1 Nền tảng & vận hành | `src/shared/` (Config, Defs, Net, Types, Util), `Services/Core` | Main, Config, Defs, Net, DebugService, TelemetryService |
| K2 Thế giới | `Services/World` | WorldService, LightingService, DoorService, NoiseService |
| K3 Người chơi | `Services/Player`, `Controllers/Player` | InteractionService, MovementService, FlashlightService, HidingService, ItemService, PingService, RoleService |
| K4 Luật của đêm | `Services/Night` | NightDirector, NightClock, TaskService, EventDirector, SanityService, KnockdownService, PlayerState |
| K5 Quái vật | `Services/Monsters` | MonsterAI, Detection, GuardAI, ShadeAI, IntruderAI, BuildingSpawner |
| K6 Meta & dữ liệu | `Services/Meta` | DataService, PartyService, LobbyService, ShopService, PayrollService, ProgressionService, CampaignService |
| K7 Trình bày | `Controllers/Presentation` | HUD, Screens, Settings, Audio, FX |

Hợp đồng giữa các cụm (API, signal, Attribute, Remote) và các luồng chính nằm trong `docs/contracts.md`. Đọc file đó trước khi gọi sang cụm khác hoặc thêm, đổi Attribute, Remote hay signal.

## 9 quy ước code

1. **Một module, một chủ.** Mỗi ModuleScript thuộc đúng một cụm; chỉ người giữ cụm đó sửa.
2. **`Init()` rồi `Start()`.** `Init` chỉ tạo state và lưu tham chiếu, không gọi service khác, không yield. `Start` mới nối signal và gọi cụm khác.
3. **Gọi cụm khác chỉ qua API công khai** trong `docs/contracts.md`. Không đọc biến nội bộ, không tìm Instance của cụm khác.
4. **Cụm phát signal, cụm khác tự nghe.** Cụm phát không cần biết ai nghe.
5. **Số nằm trong `Config`, dữ liệu nằm trong `Defs`.** Không gõ số cứng trong code.
6. **Trạng thái gửi client bằng Attribute.** Mỗi Attribute chỉ một cụm ghi; client đọc bằng `GetAttributeChangedSignal`. Chỉ `PlayerState` ghi `State`; cụm khác gọi `PlayerState.Request(p, state, reason)`.
7. **Client chỉ gửi ý định qua Remote khai báo trong `Shared/Net`.** Server kiểm tra kiểu, tần suất, khoảng cách và State rồi mới làm.
8. **Map nói chuyện với code qua tag.** Dùng CollectionService và Attribute theo World Contract; không tìm object theo tên hay đường dẫn.
9. **Luau strict.** Dòng đầu mỗi module là `--!strict`; kiểu dùng chung đặt trong `Shared/Types`.

## Cách làm việc

- Mỗi ModuleScript phải `return` đúng một giá trị ở cuối file.
- Dùng `task.wait`, `task.spawn`, `task.delay`; không dùng `wait`, `spawn`, `delay` cũ.
- Thời điểm gửi cho client lưu bằng `workspace:GetServerTimeNow()` để client tự đếm ngược.
- Người dùng nhờ sửa module thuộc cụm họ không giữ (xem `CLAUDE.local.md` nếu có): nói rõ và gợi ý báo người giữ cụm trước.
- Đổi hợp đồng thì đề xuất trước, rồi sửa `docs/contracts.md` cùng với code trong một Pull Request.
- Module chưa có (ví dụ `Shared/Util/Signal`, `Shared/Net`) thì không tự viết thay cụm khác; hỏi người dùng.
- Sửa code xong: chạy `selene src` và `stylua src` nếu có, rồi nhắc người dùng Stop, Play lại trong Studio và xem Output.

## Git

- Làm trên nhánh `ten-ban/ten-viec`; không commit thẳng lên `main`; không `git push --force`.
- Commit message tiếng Anh, ngắn, ở thể mệnh lệnh, ví dụ `Add NightClock stub`.
- Không commit `.rbxl`, `.rbxlx`, `sourcemap.json`.

## Agents và skills của dự án

- Agent `luau-reviewer`: review thay đổi theo 9 quy ước và hợp đồng, trước khi commit hay mở PR.
- Agent `studio-debugger`: tìm lỗi gốc từ Output của Studio.
- Skill `/new-service`: tạo service hoặc controller mới đúng khuôn.
- Skill `/add-remote`: thêm Remote hoặc Attribute theo hợp đồng.
- Skill `/open-pr`: commit, push nhánh và mở Pull Request theo quy trình nhóm.
