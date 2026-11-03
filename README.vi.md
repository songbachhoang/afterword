# Afterword

**Những ứng dụng mà Kobo bỏ quên.** Kế hoạch đọc sách có hộp thư Dropbox, cờ vua với
engine khoảng 2.200 Elo, cờ tướng, sudoku và trò chơi nhóm — làm riêng cho màn hình e-ink,
chạy bên trong [KOReader](https://github.com/koreader/koreader). Thử mỗi ngày trên Kobo Libra 2.

[English](README.md) · [Cài đặt](#cài-đặt) · [Ghi chú phát hành](docs/releases/v1.0.0.md)

![Afterword: tám ứng dụng trên e-ink](docs/images/hero.png)

<sub>Ảnh chụp từ KOReader khi chạy bộ tự kiểm tra của Afterword; mọi màn hình đều là plugin thật.</sub>

## Có gì bên trong

| | Ứng dụng | Làm được gì |
|---|---|---|
| 📖 | **Kế hoạch đọc** | Kệ sách giới hạn ba cuốn đang đọc, thời gian còn lại theo tốc độ đọc của bạn, hạn đọc xong đổi thành số phút mỗi ngày, và một dòng nhắc khi Kobo thức dậy. |
| 📥 | **Hộp thư Dropbox** | Bỏ sách vào Dropbox từ điện thoại, sách tự về kệ "tiếp theo" trên Kobo. Dùng được cả trên máy Kobo không có Dropbox, như Libra 2. |
| ♟ | **Cờ vua** | Engine viết bằng Lua, khoảng 2.200 Elo khi đấu với Stockfish. Chạm vào quân hoặc gõ `nf3`. |
| 帥 | **Cờ tướng** | Có chế độ học 11 bài cho người mới: từng quân cờ, sông và cung, lộ mặt tướng, chiếu và chiếu bí. |
| 🔢 | **Sudoku** | Chạm vào ô, chọn số bên dưới bàn: một số là đáp án, nhiều số thành ghi chú. Gợi ý giải thích bước tiếp theo bằng lời. |
| ⚫ | **Cờ caro · Cờ lật** | Năm con liên tiếp, chạm để phóng to, có luật chặn hai đầu; và cờ lật (Othello). |
| 🃏 | **Texas Hold'em** | Đấu với ba máy, mỗi máy một tính cách. Chỉ chơi bằng tiền ảo. |
| 🎉 | **Heads up · Guess the link** | Trò chơi nhóm: đặt Kobo lên trán, nút lật trang để báo đúng hoặc bỏ qua; bộ gợi ý có sẵn, và bộ mới do Claude viết. |

Mọi màn hình theo phong cách tối giản của
[television](https://github.com/alexpasmantier/television): một dòng `>`, khung chính, khung
kết quả và một thanh gợi ý. Mỗi lần chạm chỉ vẽ lại phần thay đổi, cứ vài nước làm mới toàn
màn hình để xóa bóng mờ, và máy suy nghĩ từng chút một nên chạm không bao giờ phải chờ.

## Cài đặt

Cần một máy Kobo (hoặc máy khác) đang chạy KOReader. Với Kobo, đó là firmware 4.x có
KOReader và NickelMenu; xem hướng dẫn [docs/kobo-setup.md](docs/kobo-setup.md) (tiếng Anh).

- **Ngay trên Kobo:** cài [AppStore plugin](https://github.com/omer-faruq/appstore.koplugin),
  tìm "Afterword" và chạm Install. AppStore cũng báo khi có bản mới.
- **Tự chép:** tải `afterword.koplugin.zip` ở mục Releases, giải nén, chép thư mục
  `afterword.koplugin` vào `.adds/koreader/plugins/` trên Kobo.
- **Từ mã nguồn:** `scripts/install.sh` chép qua cáp USB, hoặc `scripts/install.sh <ip-của-kobo>`
  qua Wi-Fi khi bật SSH server của KOReader. Cả hai đều kiểm tra từng tệp.

Sau đó khởi động lại KOReader và mở **Tools → More tools → Afterword**.

## Làm ra thế nào

Afterword do một product manager, Song Bach, làm cùng Claude Code (trợ lý lập trình của
Anthropic), phần lớn mã do Claude viết. Sức mạnh engine, bộ sinh nước đi và từng ứng dụng
đều được kiểm chứng bằng test chứ không chỉ tin lời: đếm nước đi so với engine tham chiếu,
đấu Elo với Stockfish, và mỗi ứng dụng có một bài tự kiểm tra chạy trên KOReader thật.

Chi tiết kỹ thuật, phát triển và ghi công: xem [README tiếng Anh](README.md).

Giấy phép GNU AGPL v3, giống KOReader. Không liên kết với Rakuten Kobo hay dự án KOReader.
