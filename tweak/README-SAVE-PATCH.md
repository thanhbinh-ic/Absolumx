# Absolum — Save patcher v1.1 (thay cho dylib v1.0)

## Vì sao không dùng dylib nữa

Game Absolum là .NET/MonoGame **Full-AOT**: toàn bộ code đã biên dịch sẵn
thành mã máy ARM64, binary không export bất kỳ symbol `mono_*` nào nên
`mono_runtime_invoke` không gọi được, và không có interpreter chạy code IL
lúc chơi. Dylib v1.0 (theo cách của DSSlasherMod/IL2CPP) vì vậy không thể
chạm vào game — các công tắc trong menu không có tác dụng. Hướng đúng cho
game này là **patch trực tiếp file save**.

## Định dạng Save.bin (đã giải mã từ save thật + code decompile)

- `Library/Absolum_SaveGame_Steam/Save.bin` là **protobuf-net**
  (`reflection.bin_serialize` gọi `ProtoBuf.TypeModel.Serialize`).
  Không mã hoá, không checksum/hash — sửa xong game đọc bình thường.
- `Fix` = struct `{raw: int}`, giá trị = `raw / 65536`.
- Các trường quan trọng (tag protobuf-net, xem `parse_save.py`):
  - `SaveGame` tag 6 `nextUnlockablePackId` — mở nhân vật (`> packIndex`).
  - `AdventureSaveSlot` tag 4 `assistModeModifier[2]`: tag 1
    `damageBonusMultiplier` (mặc định 100), tag 2 `damageReceivedMultiplier`.
  - `PlayerState` tag 40 `hubGold`, tag 11 `starCount`, tag 2 `continues`,
    tag 34 `baseStatOverride` (Dict<string, Fix>: `Life`, `Mana`, `Revive`,
    `Ulti`, `Gold`...), tag 51 `permanentKeysByName` (Dict<string, Fix> giữ
    các key `Perma.CO_*` qua các run), tag 55 `trainingConfig.infiniteSpecial`.

## patch_save.py làm gì

Đọc `Save.bin`, chỉ viết lại các field cần đổi, giữ nguyên từng byte còn lại:

| Tính năng | Cách patch | Cơ sở trong code |
|---|---|---|
| Bất tử | `damageReceivedMultiplier = 0` (AssistMode, cả 2 slot) + `Perma.CO_DamageTaken = 0` (nhận dame x0, code chặn dưới ở x0.1) + `Life = 9999` + `Revive = 99` + `Perma.CO_Heal = 10000` (hồi máu x100) | `AssistModeModifier.get_damage_received_multiplier()`, `Character.get_player_damage_taken_multiplier()` (clamp tối thiểu `Fix(1,10)`), `game.get_CO_heal_multiplier()` |
| Dame x100 | `damageBonusMultiplier = 1000` (x10) + `Perma.CO_NonRitualDamage = 1000` (x10) + `Perma.CO_RitualDamage = 1000` (x10) | `AssistModeModifier.get_damage_multiplier()`, `game.get_CO_non_legacy_damage_multiplier()`, `game.get_CO_legacy_damage_multiplier()` |
| Mana gần như vô hạn | `Perma.CO_ManaGain = 10000` (x100; mỗi lần nhận mana bị chặn ở 1000 nên 1 lần nhận là đầy thanh) | `Character.add_mana()`: `v = min(mana * CO_ManaGain, 1000)` |
| Tiền | `hubGold = 999999` + `Perma.CO_Shop_Prices = 1` (giá shop x0.01) + `Perma.CO_CrystalDropped = 10000` (rơi crystal x100) + `Gold` (trong run) `= 99999` | `game.add_hubGold()`, `game.get_CO_price_multiplier()` (trả `fix/100` khi khác mặc định) |
| Tuyệt kỹ | `trainingConfig.infiniteSpecial = 1` + `starCount = 999` + `Ulti = 99` + `continues = 9` | `TrainingConfig.infiniteSpecial` (chưa thấy chỗ đọc trong code decompile — có thể chỉ có tác dụng ở training mode; mana x100 mới là đường chính vì tuyệt kỹ tốn Mana) |
| Mở hết nhân vật | `nextUnlockablePackId = 99` | `CharacterSelectionScreen.is_character_unlocked()` |

## Cách dùng

```bash
python3 patch_save.py Save.bin Save.patched.bin
python3 parse_save.py Save.patched.bin   # kiểm tra lại giá trị đã đổi
```

Cài vào máy (game **đã tắt hoàn toàn**):

1. Sao lưu `Save.bin` gốc trong `Library/Absolum_SaveGame_Steam/`.
2. Chép `Save.patched.bin` đè lên `Save.bin` (và `Save.temp.bin` nếu có).
3. Mở game, kiểm tra: tiền hub, máu, dame, mana, nhân vật.

Lưu ý: `Life`/`hubGold`/`Gold` là giá trị một lần — chơi rồi sẽ tiêu hao
theo game; các key `CO_*`, AssistMode và mở nhân vật thì bền (chỉ mất khi
huynh tự đổi lại trong mục Custom Options). Hết thì gửi save mới cho muội
patch tiếp, hoặc tự chạy script này.

## Kiểm chứng

- Parser giải mã đúng toàn bộ save thật của huynh (207.845 byte, 1.810 dòng).
- File patch xong parse lại sạch, cấu trúc giống hệt bản gốc, chỉ khác đúng
  các giá trị đã patch (+16 byte do varint dài ra).
- **Chưa kiểm chứng live**: chờ huynh chép vào máy và chơi thử.
