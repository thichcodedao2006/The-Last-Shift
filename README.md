# Ca Trực Cuối (The Last Shift)

Game kinh dị co-op trên Roblox.

Repo này chỉ chứa **code Luau**. Map và model nằm trong place trên Roblox. Code được đưa vào Roblox Studio bằng **[Rojo](https://rojo.space)**: bạn viết code trong VS Code, mỗi lần lưu file thì Rojo tự cập nhật sang Studio.

Lần đầu tham gia: làm **mục 1** rồi **mục 2**. Từ lần sau chỉ cần **mục 2**.

---

## 1. Cài đặt (mỗi máy chỉ làm một lần)

### 1.1. Cài phần mềm

| Phần mềm | Tải ở đâu | Ghi chú |
|---|---|---|
| Git for Windows | https://git-scm.com/download/win | Cứ để các lựa chọn mặc định khi cài |
| Visual Studio Code | https://code.visualstudio.com | Biểu tượng màu **xanh dương**. Đừng nhầm với Visual Studio (màu tím) |
| Roblox Studio | https://create.roblox.com | Đăng nhập tài khoản Roblox của bạn |

### 1.2. Cài Rokit

Rokit giúp cài đúng phiên bản Rojo mà dự án đang dùng (ghi trong file `rokit.toml`).

Mở **PowerShell**: bấm Start, gõ `powershell` rồi Enter. Dòng lệnh phải bắt đầu bằng `PS`; không thấy `PS` nghĩa là bạn đang ở cmd.

> [!TIP]
> Muốn cài Rokit vào ổ khác thay vì ổ C thì chạy hai dòng này **trước** lệnh cài. Đường dẫn đổi tùy ý, nhưng nên giữ đuôi `\.rokit`:
>
> ```powershell
> [Environment]::SetEnvironmentVariable("ROKIT_ROOT", "D:\Tools\.rokit", "User")
> $env:ROKIT_ROOT = "D:\Tools\.rokit"
> ```

Cài Rokit:

```powershell
Invoke-RestMethod https://raw.githubusercontent.com/rojo-rbx/rokit/main/scripts/install.ps1 | Invoke-Expression
```

Cài xong, **đóng PowerShell rồi mở lại**, gõ `rokit --version`. Hiện số phiên bản là được.

### 1.3. Clone repo

Trước hết, chấp nhận lời mời vào repo. GitHub gửi lời mời qua email; bạn cũng có thể xem ở https://github.com/notifications.

Trong PowerShell, chuyển tới thư mục bạn muốn để code (ví dụ `D:\Projects`, chưa có thì tạo trước) rồi clone:

```powershell
cd D:\Projects
git clone https://github.com/TEN_GITHUB/The-Last-Shift.git
cd The-Last-Shift
code .
```

- Lần đầu clone, Windows sẽ hỏi đăng nhập GitHub. Chọn **Sign in with your browser**.
- Lệnh `code .` mở thư mục repo bằng VS Code. Cũng có thể mở VS Code rồi chọn **File → Open Folder**.

### 1.4. Cài extension cho VS Code

Khi VS Code hỏi *Do you trust the authors of the files in this folder?*, chọn **Yes, I trust the authors**.

Mở terminal trong VS Code (**Terminal → New Terminal**) rồi chạy:

```powershell
code --install-extension JohnnyMorganz.luau-lsp
code --install-extension JohnnyMorganz.stylua
code --install-extension Kampfkarren.selene-vscode
```

Hoặc mở khung Extensions (Ctrl+Shift+X) và tìm theo tên: **Luau Language Server**, **StyLua**, **Selene**.

### 1.5. Cài Rojo và plugin Rojo cho Studio

Vẫn trong terminal của VS Code (terminal đang ở thư mục repo), chạy:

```powershell
rokit install
```

Lệnh này cài đúng phiên bản các công cụ ghi trong `rokit.toml` (Rojo, Selene, StyLua). Nếu Rokit hỏi có tin tưởng (trust) công cụ nào không, chọn **yes**. Gõ `rojo --version` để kiểm tra: hiện số phiên bản là được.

Tiếp theo **tắt Roblox Studio**, rồi chạy:

```powershell
rojo plugin install
```

Mở lại Studio: trong menu **Plugins** đã có **Rojo**.

---

## 2. Kết nối VS Code với Studio (làm mỗi lần ngồi code)

**Bước 1. Mở place để làm việc.**

- Chưa có map: tạo một Baseplate mới.
- Đã có map: mở place chung của nhóm (phải được trưởng nhóm mời vào game trên Roblox trước). Chọn **File → Save to File As…** để lưu một bản sao `.rbxl` của riêng bạn, rồi làm việc trên bản sao đó. Lý do xem ở quy tắc 3, mục 3.

**Bước 2. Chạy Rojo.** Trong terminal của VS Code, chạy:

```powershell
rojo serve
```

- Rojo báo đang chạy ở cổng `34872` là được.
- Để terminal này chạy suốt lúc code; muốn tắt thì bấm Ctrl+C.
- Nếu Windows hỏi về tường lửa, chọn **Allow**.
- Cần gõ lệnh khác thì mở thêm terminal bằng dấu **+** ở góc khung Terminal.

**Bước 3. Connect.** Trong Studio, chọn **Plugins → Rojo → Connect**, giữ nguyên `localhost` và `34872`.

- Lần đầu, Studio hỏi có cấp quyền cho plugin Rojo không: chọn **Allow**.
- Rojo hiện danh sách những thay đổi sẽ đưa vào place: chọn **Accept**.

**Bước 4. Kiểm tra Explorer.** Phải thấy:

- `ServerScriptService` có `Main` và `Services`
- `ReplicatedStorage` có `Shared`
- `StarterPlayer → StarterPlayerScripts` có `Main` và `Controllers`

**Bước 5. Chạy thử.** Mở **Window → Output** (Studio giao diện cũ: **View → Output**), rồi bấm **Play** (F5). Output phải có hai dòng sau, và không có dòng chữ đỏ nào:

```
[Main] Server đã chạy bootstrap
[Main] Client đã chạy bootstrap
```

Vậy là xong. Từ giờ bạn sửa code trong VS Code và bấm **Ctrl+S**, Studio sẽ tự cập nhật. Mỗi lần mở lại Studio hoặc chạy lại `rojo serve`, nhớ bấm **Connect** lại.

> [!NOTE]
> Rojo chỉ cập nhật place đang chỉnh sửa, không cập nhật ván đang Play. Sửa code xong thì bấm **Stop** rồi Play lại mới thấy thay đổi.

---

## 3. Quy tắc bắt buộc

1. **Chỉ sửa code trong VS Code.** Rojo chỉ đồng bộ một chiều, từ file sang Studio. Code sửa thẳng trong Studio sẽ bị ghi đè và không bao giờ vào Git.
2. **Không đặt đồ thủ công vào các thư mục do Rojo quản lý:** `ServerScriptService.Services`, `ReplicatedStorage.Shared`, `StarterPlayerScripts.Controllers`. Thứ gì trong đó mà không có trong repo sẽ bị Rojo xoá khi Connect. Map, model hay UI dựng trong Studio thì để ở chỗ khác (Workspace, ServerStorage…).
3. **Chỉ Connect Rojo vào bản sao riêng của bạn**, không Connect vào place chung (Team Create). Nếu Connect vào place chung, code chưa được duyệt của bạn sẽ vào place của cả nhóm. Mỗi thứ Tư, trưởng nhóm sẽ đưa code của nhánh `main` vào place chung.
4. **Không commit file place** (`.rbxl`, `.rbxlx`). File `.gitignore` đã chặn sẵn.
5. **Mỗi module có một người phụ trách** (xem tài liệu Technical Architecture). Muốn sửa module của người khác thì nhắn người đó trước.

---

## 4. Làm việc hằng ngày với Git

Không code thẳng trên nhánh `main`. Mỗi việc làm trên một nhánh riêng; làm xong thì gửi Pull Request để người khác xem trước khi gộp vào `main`.

```powershell
# 1. Lấy code mới nhất
git checkout main
git pull

# 2. Tạo nhánh cho việc sắp làm, đặt tên theo dạng: ten-ban/ten-viec
git checkout -b truong/player-state

# 3. Code, lưu, test trong Studio... rồi ghi lại vào Git
git status
git add .
git commit -m "Add PlayerState service"

# 4. Đẩy nhánh lên GitHub
git push -u origin truong/player-state
```

`git status` cho bạn xem trước những file sắp được commit. Sau khi push:

5. Vào trang repo trên GitHub, bấm **Compare & pull request**, rồi **Create pull request**.
6. Một bạn khác xem lại; nếu ổn thì bấm **Merge pull request**.
7. Sang việc tiếp theo thì quay lại bước 1.

---

## 5. Code nằm ở đâu

| Trong repo | Trong Studio |
|---|---|
| `src/server/Main.server.lua` | `ServerScriptService.Main` |
| `src/server/Services/` | `ServerScriptService.Services` |
| `src/client/Main.client.lua` | `StarterPlayer.StarterPlayerScripts.Main` |
| `src/client/Controllers/` | `StarterPlayer.StarterPlayerScripts.Controllers` |
| `src/shared/` | `ReplicatedStorage.Shared` |

Đuôi file quyết định loại script: `.server.lua` thành Script, `.client.lua` thành LocalScript, các file `.lua` còn lại thành ModuleScript.

**Thêm service mới:** tạo file `src/server/Services/<TênCụm>/<TênService>.lua`. `Main` tự tìm và chạy mọi module trong `Services`, nên không phải đăng ký thêm ở đâu. Controller phía client làm tương tự, trong `src/client/Controllers/`. Khung mẫu:

```lua
--!strict
local MyService = {}

function MyService.Init(services)
	-- Chuẩn bị. Có thể lấy service khác qua services.TenService, nhưng chưa gọi hàm của nó ở đây
end

function MyService.Start()
	-- Bắt đầu chạy logic
end

return MyService -- bắt buộc phải có; thiếu dòng này sẽ gặp lỗi "Module code did not return exactly one value"
```

---

## 6. Lỗi hay gặp

| Lỗi | Cách sửa |
|---|---|
| Mở nhầm Visual Studio (màu tím), không tìm thấy extension | Dùng VS Code (màu xanh dương). |
| `'Invoke-RestMethod' is not recognized` | Bạn đang ở cmd. Gõ `powershell` rồi chạy lại lệnh. |
| `rokit` hoặc `rojo` *is not recognized* | Đóng hết terminal và VS Code rồi mở lại. Vẫn lỗi thì chạy lệnh làm mới PATH ở ngay dưới bảng này. |
| VS Code gạch đỏ `game`, `script`… | Đóng rồi mở lại VS Code để luau-lsp tạo `sourcemap.json`, hoặc chạy `rojo sourcemap default.project.json --output sourcemap.json`. |
| Bấm Connect không được | Kiểm tra terminal còn chạy `rojo serve`, và cổng đúng là `34872`. |
| Rojo báo plugin và server khác phiên bản | Tắt Studio, rồi chạy lại `rojo plugin install` trong thư mục repo. |
| Output: `Module code did not return exactly one value` | Có module bị trống hoặc thiếu `return` ở cuối. Dòng ngay dưới `Stack Begin` chỉ ra chỗ gọi `require`; module được `require` ở dòng đó là module cần sửa. |
| Output: `Requested module experienced an error while loading` | Đây là lỗi kéo theo. Kéo lên tìm dòng chữ đỏ đầu tiên, đó mới là lỗi gốc. |

Lệnh làm mới PATH:

```powershell
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
```

---

## 7. Dùng Claude Code

Repo đã có sẵn cấu hình để Claude Code hiểu dự án: quy ước, hợp đồng giữa các cụm, cùng một số agent và skill dùng chung.

### 7.1. Cài đặt

Cần tài khoản Claude có Claude Code: gói Pro, Max, Team, Enterprise hoặc tài khoản Console. Gói miễn phí không có Claude Code.

- **Trong VS Code (dễ nhất):** mở Extensions (Ctrl+Shift+X), tìm **Claude Code** của Anthropic, bấm **Install**. Cần VS Code 1.94 trở lên.
- **Trong terminal:** chạy lệnh này trong PowerShell, rồi mở terminal mới và gõ `claude --version` để kiểm tra:

```powershell
irm https://claude.ai/install.ps1 | iex
```

Lần đầu mở, Claude Code yêu cầu đăng nhập qua trình duyệt. Luôn mở Claude Code ở **thư mục gốc của repo** (gõ `claude` trong terminal của VS Code, hoặc mở khung Claude Code của extension) để nó đọc được cấu hình bên dưới.

### 7.2. Trong repo có gì

| File | Dùng để |
|---|---|
| `CLAUDE.md` | Quy ước và kiến trúc. Claude Code tự đọc ở đầu mỗi phiên |
| `docs/contracts.md` | Hợp đồng giữa các cụm: API, signal, Attribute, Remote, luồng chính |
| `.claude/settings.json` | Quyền dùng chung: lệnh nào chạy không cần hỏi, lệnh nào bị chặn |
| `.claude/agents/luau-reviewer.md` | Agent review code theo 9 quy ước và hợp đồng |
| `.claude/agents/studio-debugger.md` | Agent tìm lỗi gốc từ Output của Studio |
| `.claude/skills/new-service/` | Tạo service hoặc controller mới đúng khuôn |
| `.claude/skills/add-remote/` | Thêm Remote hoặc Attribute theo hợp đồng |
| `.claude/skills/open-pr/` | Commit, push nhánh và mở Pull Request |

### 7.3. Cách dùng

Cứ nói chuyện bình thường bằng tiếng Việt; Claude tự chọn agent hay skill phù hợp. Muốn gọi thẳng thì:

- `/new-service NoiseService World`: tạo service mới.
- `/add-remote Crouch`: thêm Remote mới.
- `/open-pr Thêm stub NightClock`: đóng gói việc đã làm thành Pull Request.
- "Dùng luau-reviewer review thay đổi của mình": review trước khi mở PR.
- Dán nguyên đoạn Output có chữ đỏ rồi hỏi "lỗi gì đây, dùng studio-debugger".

### 7.4. Ghi chú riêng của bạn

Tạo file `CLAUDE.local.md` ở thư mục gốc để ghi những gì chỉ đúng với bạn, ví dụ:

```markdown
Mình là Nam, giữ cụm K3 Người chơi và K5 Quái vật.
Tên nhánh của mình bắt đầu bằng nam/.
```

File này đã nằm trong `.gitignore` nên không bị commit. Quyền riêng của bạn (ví dụ cho phép thêm lệnh) để trong `.claude/settings.local.json`, cũng không bị commit.

### 7.5. Lưu ý

- Claude Code cũng phải theo các quy tắc ở mục 3. Đọc lại thay đổi của Claude trước khi commit: bạn vẫn là người chịu trách nhiệm cho code của mình.
- Muốn sửa hay thêm agent, skill, quy ước thì sửa file trong `.claude/` hoặc `CLAUDE.md` rồi mở Pull Request như với code.
- Đổi hợp đồng thì sửa `docs/contracts.md` và tài liệu Technical Architecture trong cùng một Pull Request.
