---
name: open-pr
description: Đóng gói thay đổi theo quy trình Git của nhóm Ca Trực Cuối - kiểm tra nhánh, format và lint, commit, push nhánh rồi mở Pull Request vào main.
disable-model-invocation: true
argument-hint: "[mô tả ngắn việc đã làm]"
---

# Mở Pull Request theo quy trình nhóm

Việc đã làm: $ARGUMENTS

Làm lần lượt; gặp gì bất thường thì dừng lại hỏi người dùng.

1. Chạy `git status` và `git branch --show-current`.
   - Đang ở `main`: tạo nhánh mới tên `ten-ban/ten-viec` bằng `git switch -c <tên-nhánh>` (hỏi tên người dùng nếu `CLAUDE.local.md` không ghi). Thay đổi chưa commit sẽ đi theo sang nhánh mới.
   - Có file lạ (`.rbxl`, `sourcemap.json`, file nằm ngoài `src/`, `docs/`, `.claude/`) thì hỏi trước khi thêm.
2. Chạy `stylua src` rồi `selene src` nếu máy có. Selene báo lỗi thì sửa, hoặc hỏi người dùng trước khi commit.
3. Cho người dùng xem `git diff --stat` và đề xuất commit message tiếng Anh, thể mệnh lệnh, dưới 60 ký tự. Người dùng đồng ý thì `git add` đúng các file liên quan rồi `git commit`.
4. Đẩy nhánh: `git push -u origin <tên-nhánh>`.
5. Mở Pull Request vào `main`:
   - Máy có GitHub CLI (`gh --version` chạy được): `gh pr create --base main --fill`.
   - Không có: bảo người dùng vào trang repo trên GitHub, bấm **Compare & pull request**, rồi **Create pull request**.
6. Nhắc người dùng nhờ người giữ cụm liên quan review. Nếu thay đổi chạm hợp đồng thì ghi rõ trong mô tả PR và kiểm tra `docs/contracts.md` đã được cập nhật.

Không bao giờ commit thẳng lên `main`, không `git push --force`.
