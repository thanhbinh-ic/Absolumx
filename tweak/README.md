> **v2 (28/11/2026):** dylib nay doi sang va `Save.bin` ngay luc nap (constructor chay truoc khi game doc save),
> vi game Full-AOT khong cho hook bang Mono API (v1 -> `AbsolumMod_v1_mono.mm.old`). Logic va o `AbsolumSavePatch.hpp`
> (struct `Config` bat/tat tung tinh nang, doi he so sat thuong). Menu noi cua v1 da bo. Build/inject giu nguyen.
> Chua build duoc tren iOS o day; phan loi C++ da test parity tren Linux.

# AbsolumMod v1.0.0 — tweak cho game Absolum (Apple Arcade, iOS)

Mod menu cho game **Absolum v1.0.144** (`store.ipa.absolum`, repo phân tích:
thanhbinh-ic/Absolumx). Chỉ chơi đơn / offline.

## Tính năng

| Tính năng | Cách làm trong code (tên thật trong `Absolum.dll`) |
|---|---|
| 🛡️ Bất tử | `Body.set_Life(MaxLife)` + `Character.minimumLife = MaxLife` (sàn máu trong `Body::life_substract`) + `invincibleTimer`/`ultraInvincibleTimer` = 60000, áp lại mỗi 2s khi bật "Tự áp lại". `IsGodMode` hardcode `false` và `HasInfiniteLife` trả `false` với player nên không dùng hai cái đó. |
| ⚔️ Tăng sát thương x1–x10 | `SaveGame.get_slot().AssistModeModifier[0].damageBonusMultiplier = 100 × N` và `damageReceivedMultiplier = 0` khi bật bất tử (hệ Assist Mode có sẵn của game; hai hàm `get_damage_multiplier()` / `get_damage_received_multiplier()` tự trả 1 khi online). Lưu ý: `Character.get_player_damage_taken_multiplier()` kẹp tối thiểu 0.1 ở một đường tính khác, nên đừng ngạc nhiên nếu một vài nguồn dame vẫn gây 10%. |
| 🔮 Mana vô hạn | `Body.set_Mana(MaxMana)` áp lại liên tục + thử `PlayerState.set_adventureKey("Perma.CO_ManaGain", …)` (hồi mana ×100 qua `game.get_CO_Mana_Gain()`). |
| 💰 Vô hạn tiền | Nút cộng 999.999 `hubGold` (`game.add_hubGold(int)`); chế độ tự áp lại sẽ bù khi tụt dưới 999.999. Đây là tiền meta giữa các run; tiền rơi trong run (`LootItemGold.goldMultiplier`) là từng món rơi, không có hệ số toàn cục duy nhất nên v1 không nhân nó. |
| 🌟 Tuyệt kỹ vô hạn | Special tốn Mana (điều kiện `chr_stat_condition`, stat `Mana`, `lowerStatOnSuccess`) nên mana đầy là nền chính; thêm `PlayerState.starCount = 999` / `Character.StarCount = 999`, `TrainingConfig.infiniteSpecial` + `infiniteStars`, `GameState.trainingInfiniteSpecial` (hai cờ sau chủ yếu cho chế độ Training — best-effort). |

Mặc định mở game **không tự áp mod nào**. Công tắc BẬT/TẮT từng tính năng,
nút "Áp dụng tất cả", công tắc "Tự áp lại mỗi 2s" mặc định TẮT. Đóng menu sẽ
tự ẩn nút nổi; **chạm 3 ngón tay 3 lần** để hiện lại (giống DSSlasherMod v4).

## Trạng thái kiểm chứng — đọc kỹ

- **CHƯA biên dịch, CHƯA test live.** Máy muội Linux không có Xcode/iOS SDK.
- **Vấn đề lớn nhất đã xác minh offline:** binary `Absolum` (38 MB) **không
  export bất kỳ symbol `mono_*` nào** (kiểm bằng lief: 715 exported symbol,
  0 `mono_*`; symtab 1871 symbol, 0 `mono_*`; chỉ có 8 hàm `xamarin_*` chung
  chung). Mono link tĩnh và đã strip. Vì vậy `dlsym(RTLD_DEFAULT,
  "mono_runtime_invoke")` **dự kiến THẤT BẠI** trên bản này — khác hẳn
  DSSlasher (Unity export `il2cpp_*`).
- Code vẫn resolve bằng `dlsym` trước (đúng cách làm của DSSlasherMod): nếu
  một bản game/runtime khác có export thì Engine A chạy ngay. Nếu không,
  menu hiện `Mono: KHONG TIM THAY` và tweak chuyển sang chế độ **Dump Save**.
- **Nút "💾 Dump Save.bin / Config.txt"** (chạy được cả khi Mono không có):
  copy `Library/Absolum_SaveGame_Steam/Save.bin` + `Config.txt` (+ các
  `*.savebackup.bin`) ra `Documents/AbsolumMod/` kèm file `AbsolumMod-probe.txt`.
  Huynh xuất thư mục này ra (Files app / iTunes) gửi lại muội — đó là dữ liệu
  để viết **v1.1**: patcher save đúng format serializer nhị phân riêng của
  game, hoặc tìm offset AOT của các hàm đã xác định.
- **Không patch IL trong dll:** game chạy AOT-only, các hàm chính đã biên dịch
  sẵn thành code native nên sửa IL không có tác dụng với chúng (dù binary có
  chứa code interpreter của Mono, chưa xác minh interpreter có bật lúc chạy).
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

1. Nút ⚔️ có hiện không? Menu mở được không? Dòng trạng thái Mono ghi gì?
2. Bấm "Dump Save" rồi gửi lại muội toàn bộ thư mục `Documents/AbsolumMod/`
   (đặc biệt `Save.bin` + `AbsolumMod-probe.txt`).
3. Nếu Mono báo SẴN SÀNG (bất ngờ tốt): thử từng công tắc trong màn chơi rồi
   báo cái nào ăn, cái nào không.
4. Nếu Mono KHÔNG TÌM THẤY (dự kiến): chỉ cần mục 2, muội viết v1.1 theo
   hướng patch save / offset AOT từ dữ liệu thật đó.

## File trong thư mục này

- `AbsolumMod.mm` — dylib chính (menu nổi + 5 tính năng + Mono probe + Dump Save)
- `build.sh` — build dylib trên macOS (clang++, arm64 + arm64e)
- `build-dylib.yml` — workflow GitHub Actions (chỉ build dylib, không build .deb nữa)
- `inject.sh` — tiêm dylib vào IPA gốc + ký lại (macOS)
- `package-deb.sh` — đóng gói .deb từ dylib đã build
- `debian/` — layout gói .deb (`DEBIAN/control`, `DEBIAN/postinst`,
  filter bundle `store.ipa.absolum`)
