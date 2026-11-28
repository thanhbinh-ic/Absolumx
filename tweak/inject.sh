#!/bin/bash
# Tiêm AbsolumMod.dylib vào IPA gốc ĐẦY ĐỦ rồi ký lại bằng chứng chỉ của huynh.
# CHỈ chạy trên macOS. IPA gốc phải là bản đầy đủ, đã giải mã, KHÔNG phải
# bản dựng lại từ repo Absolumx (repo đó chỉ là nội dung IPA đã giải mã để
# phân tích; dựng lại từ repo có thể thiếu file/lỗi chữ ký).
#
# Cách dùng:
#   CERT="Apple Development: Ten Cua Huynh (TEAMID)"  # xem bằng: security find-identity -v -p codesigning
#   bash inject.sh /duong/dan/Absolum-goc.ipa "$CERT"
# Kết quả: AbsolumMod.ipa trong thư mục hiện tại, cài bằng công cụ
# sideload quen thuộc của huynh như thường lệ (Esign / Sideloadly).
# Cách khác không cần macOS: lấy AbsolumMod.dylib từ artifact của workflow,
# dùng tính năng Tweak Injection của Esign trên điện thoại để tiêm thẳng.
set -e
IPA="$1"
CERT="$2"
if [ -z "$IPA" ] || [ -z "$CERT" ]; then
  echo "Dung: bash inject.sh <ipa-goc.ipa> \"<ten-chung-chi>\""
  exit 1
fi
if [ ! -f AbsolumMod.dylib ]; then
  echo "Thieu AbsolumMod.dylib, chay bash build.sh truoc."
  exit 1
fi
rm -rf inject-work
mkdir -p inject-work
cd inject-work
unzip -q "$IPA"
APP=$(ls -d Payload/*.app | head -n 1)
echo "App: $APP"
# Lấy entitlements gốc trước khi strip, để ký lại giữ nguyên quyền.
codesign -d --entitlements :- "$APP" > entitlements.plist 2>/dev/null || echo '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict/></plist>' > entitlements.plist
mkdir -p "$APP/Frameworks"
cp ../AbsolumMod.dylib "$APP/Frameworks/AbsolumMod.dylib"
BIN="$APP/$(basename "$APP" .app)"
# Tiêm load command. Ưu tiên insert_dylib, fallback optool.
if command -v insert_dylib >/dev/null 2>&1; then
  insert_dylib --inplace --all-yes --overwrite --strip-codesignature \
    "@executable_path/Frameworks/AbsolumMod.dylib" "$BIN"
elif command -v optool >/dev/null 2>&1; then
  optool install -c load -p "@executable_path/Frameworks/AbsolumMod.dylib" -t "$BIN"
else
  echo "Can insert_dylib hoac optool. Cai mot trong hai roi chay lai."
  echo "  insert_dylib: build tu github Tyilo/insert_dylib"
  echo "  optool: brew install optool"
  exit 1
fi
# Ký lại: framework trước, app sau. --deep chỉ dùng ở bước cuối cho gọn.
for f in "$APP"/Frameworks/*.framework; do
  [ -d "$f" ] && codesign -f -s "$CERT" "$f" 2>/dev/null || true
done
codesign -f -s "$CERT" --entitlements entitlements.plist "$APP/Frameworks/AbsolumMod.dylib"
codesign -f -s "$CERT" --entitlements entitlements.plist --deep "$APP"
zip -r -y ../AbsolumMod.ipa Payload >/dev/null
cd ..
echo "OK: AbsolumMod.ipa"
echo "Cai file nay bang chung chi / cong cu sideload cua huynh như binh thuong."
echo "Vao game, thay nut ⚔️ noi o goc man hinh la tweak da load."
