#!/bin/bash
# Đóng gói AbsolumMod.dylib thành file .deb (Cydia/Sileo, máy jailbreak).
# Chạy từ thư mục tweak/ sau khi đã có AbsolumMod.dylib (xem build.sh hoặc
# tải artifact AbsolumMod-dylib từ GitHub Actions về rồi đặt vào đây).
# Trên macOS cần `brew install dpkg` trước; trên Ubuntu có sẵn dpkg-deb.
# Kết quả: com.thanhbinh.absolummod_1.0.0_iphoneos-arm.deb
#
# LƯU Ý: .deb này chỉ dùng cho máy JAILBREAK (cài qua Cydia/Sileo, dylib
# được nạp bằng MobileSubstrate vào app có bundle id store.ipa.absolum).
# Máy của huynh KHÔNG jailbreak — huynh dùng bản dylib + inject.sh / Esign
# để tiêm vào IPA rồi sideload như DSSlasherMod, KHÔNG dùng file .deb này
# để tiêm IPA. File .deb được làm theo yêu cầu "viết file tweak .deb",
# và để sẵn cho trường hợp huynh dùng máy jailbreak sau này.
set -e
cd "$(dirname "$0")"
if [ ! -f AbsolumMod.dylib ]; then
  echo "Thieu AbsolumMod.dylib, chay bash build.sh truoc hoac tai artifact ve."
  exit 1
fi
if ! command -v dpkg-deb >/dev/null 2>&1; then
  echo "Can dpkg-deb. Ubuntu: co san. macOS: brew install dpkg"
  exit 1
fi
rm -rf deb-build
mkdir -p deb-build
cp -r debian/* deb-build/
mkdir -p deb-build/Library/MobileSubstrate/DynamicLibraries
cp AbsolumMod.dylib deb-build/Library/MobileSubstrate/DynamicLibraries/AbsolumMod.dylib
# Filter plist: chỉ nạp vào app Absolum (bundle id trong Info.plist gốc).
cat > deb-build/Library/MobileSubstrate/DynamicLibraries/AbsolumMod.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Filter</key>
	<dict>
		<key>Bundles</key>
		<array>
			<string>store.ipa.absolum</string>
		</array>
	</dict>
</dict>
</plist>
EOF
# dpkg-deb yêu cầu thư mục DEBIAN có quyền 0755-0775 (thư mục làm việc
# trên máy muội mặc định 0770 nên phải chmod lại, nếu không sẽ lỗi
# "control directory has bad permissions").
# 28/11/2026: dpkg-deb trên Ubuntu 24.04 mặc định nén bằng zstd nên .deb
# chứa data.tar.zst — Esign không nhận (báo "Không tìm thấy data.tar.*").
# Ép -Zgzip để .deb chứa data.tar.gz, Esign đọc được.
chmod 755 deb-build/DEBIAN
chmod 644 deb-build/DEBIAN/control
chmod 755 deb-build/DEBIAN/postinst
DEB="com.thanhbinh.absolummod_1.0.0_iphoneos-arm.deb"
rm -f "$DEB"
dpkg-deb -Zgzip --build deb-build "$DEB"
echo "OK: $DEB"
dpkg-deb --info "$DEB"
dpkg-deb --contents "$DEB"
