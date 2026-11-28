# AbsolumMod v2.0.0 — tweak cho game Absolum (Apple Arcade, iOS)

Mod menu cho game **Absolum v1.0.144** (`store.ipa.absolum`, repo phân tích:
thanhbinh-ic/Absolumx). Chỉ chơi đơn / offline.

## Tính năng (v2 — dựa trên hệ Assist Mode có sẵn của game)

Game có sẵn menu **Tạm dừng → "Tùy chọn hỗ trợ"** với 2 thanh trượt
(Sát thương nhận vào / Sát thương gây ra). Hai thanh đó ghi vào 2 field
int của object `AssistModeModifier` trong heap; code game đọc
`get_damage_multiplier() = damageBonusMultiplier / 100` và
`get_damage_received_multiplier() = damageReceivedMultiplier / 100`
(cả hai tự trả 1 khi online). Menu v2 ghi thẳng 2 field đó vào bộ nhớ,
mở rộng tầm của thanh trượt gốc:

| Mục trong menu | Tầm | Mặc định |
|---|---|---|
| ⚔️ Sát thương gây ra | 100%–1000% (bước 100%, tức x1–x10) | **1000%** |
| 🛡️ Sát thương nhận vào | 0%–100% (bước 10%) | **0%** (≈ bất tử: hệ số 0 ở đường Assist chính) |

Cách tìm object: quét heap (vùng private, đọc được, không thực thi) tìm
cặp int32 `(100, 100)` hoặc giá trị đã ghi, có 8 byte trước đó là con trỏ
vtable trỏ vào `__DATA` của chính binary; gom theo vtable, lấy nhóm đông
nhất. Quét lại + ghi lại mỗi 2s để bắt object mới khi game load lại save.
Tắt công tắc chính = ghi lại 100/100 rồi dừng. Nút "🔍 Quét lại" quét tay,
nút "↩️ Khôi phục" trả về 100/100. Trạng thái menu đọc lại giá trị thật
từ bộ nhớ để xác nhận đã ghi.

**v2 chỉ có 2 tính năng trên.** Mana / tiền / tuyệt kỹ của v1 không làm
được bằng cơ chế này (chúng không nằm trong AssistMode) nên đã bỏ.

## Lịch sử — vì sao lại là v2

- **v1.0 (dylib, Engine Mono qua `dlsym mono_runtime_invoke`): THẤT BẠI live.**
  Binary không export symbol `mono_*` nào (Mono link tĩnh, đã strip) nên
  không gọi được gì vào game. Nút ⚔️ có hiện nhưng công tắc không tác dụng.
- **v1.1 (patch file `Save.bin` bằng parser protobuf-net): THẤT BẠI live.**
  Chép `Save.patched.bin` vào thì game chơi mới luôn (chưa rõ nguyên nhân —
  nghi 1 giá trị Fix tràn int32, vd Gold 99999 → raw 6.553.534.464 >
  INT32_MAX). Huynh cũng không muốn cơ chế đè file save nên bỏ hẳn.
  Công cụ patch save vẫn giữ trong repo (`parse_save.py`, `patch_save.py`,
  `README-SAVE-PATCH.md`) để tham khảo, không dùng nữa.
- **v2.0 (hiện tại):** quét heap + ghi trực tiếp 2 field AssistMode.
  Không gọi mono, không đụng file save.

## Trạng thái kiểm chứng — đọc kỹ

- **CHƯA biên dịch, CHƯA test live.** Máy muội Linux không có Xcode/iOS SDK.
- Build qua GitHub Actions (macos-15) sẽ cho biết có biên dịch được không;
  test live trên máy huynh mới biết quét heap có tìm đúng object không.
  Nếu menu báo "tìm thấy 0 object" thì quét chưa khớp — bấm "🔍 Quét lại"
  sau khi đã vào hub / đang trong run (lúc đó save đã load, object mới có).
- **Không đụng online:** các hàm multiplier tự trả 1 khi `game.IsOnline`;
  `Libs.dll` là Epic Online Services (có AntiCheat). Chỉ test trên tài khoản
  và máy của huynh, chế độ chơi đơn.


## Build (GitHub Actions — giống DSSlasherMod)

1. Đưa cả thư mục `tweak/` này vào repo (repo riêng cho tweak, **không** đẩy
   vào repo Absolumx chứa dump game). Copy `tweak/build-dylib.yml` vào
   `.github/workflows/build-dylib.yml` trong repo đó (đẩy trực tiếp vào
   `.github/workflows/` từng bị GitHub chặn 403 — huynh tự chuyển file bằng
   git trên Windows hoặc tạo file mới trên web GitHub).
2. Tab Actions → Run workflow. Job `build` (macos-15) build dylib.
3. Tải artifact `AbsolumMod-dylib` (giữ 7 ngày) — file zip chứa
   `AbsolumMod.dylib`, giải ra dùng thẳng trong Esign.

Build tay trên macOS: `bash tweak/build.sh` → `tweak/AbsolumMod.dylib`.
Đóng gói .deb tay: `bash tweak/package-deb.sh` (cần `dpkg-deb`;
macOS: `brew install dpkg`).

## Tiêm vào IPA (máy KHÔNG jailbreak — cách của huynh)

- Dùng dylib: `bash tweak/inject.sh /duong/dan/Absolum-goc.ipa "Apple Development: Ten (TEAMID)"`
  → `AbsolumMod.ipa`, cài bằng Esign/Sideloadly như thường lệ. Hoặc dùng tính
  năng Tweak Injection của Esign trên điện thoại, tiêm thẳng `AbsolumMod.dylib`.
- IPA gốc phải là bản đầy đủ đã giải mã, không dựng lại từ repo Absolumx.
- **File `.deb` chỉ dùng cho máy JAILBREAK** (cài qua Cydia/Sileo, dylib nạp
  bằng MobileSubstrate, filter bundle `store.ipa.absolum`). Máy huynh không
  jailbreak thì **không** dùng `.deb` để tiêm IPA.

## Test live — gửi lại muội những thứ này

1. Nút ⚔️ có hiện không? Menu mở được không? Dòng "AssistMode: tìm thấy"
   ghi mấy object?
2. Vào run đánh thử: dame có to lên không (1 hit chết quái thường)? Bị
   quái đánh có mất máu không?
3. Chụp lại dòng "Đọc lại từ bộ nhớ" trong menu (xác nhận giá trị đã ghi).
4. Nếu báo 0 object: bấm "🔍 Quét lại" khi đang trong run rồi báo lại.

## File trong thư mục này

- `AbsolumMod.mm` — dylib chính v2 (menu nổi + quét heap AssistMode, dame 100–1000%, nhận dame 0–100%)
- `build.sh` — build dylib trên macOS (clang++, arm64 + arm64e)
- `build-dylib.yml` — workflow GitHub Actions (chỉ build dylib, không build .deb nữa)
- `inject.sh` — tiêm dylib vào IPA gốc + ký lại (macOS)
- `package-deb.sh` — đóng gói .deb từ dylib đã build
- `debian/` — layout gói .deb (`DEBIAN/control`, `DEBIAN/postinst`,
  filter bundle `store.ipa.absolum`)
