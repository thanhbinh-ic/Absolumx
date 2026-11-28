#!/bin/bash
# Build AbsolumMod.dylib trên macOS có Xcode. Chạy từ thư mục tweak/:
#   bash build.sh
# Kết quả: AbsolumMod.dylib (fat arm64 + arm64e, iOS 15.0+)
# Build cả 2 slice để khỏi kẹt dyld trên máy arm64e (iPhone đời mới).
set -e
cd "$(dirname "$0")"
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
# Phải dùng clang++ chứ không phải clang: file .mm biên dịch thành
# Objective-C++, lúc link cần runtime C++ (__gxx_personality_v0).
# Dùng clang thì biên dịch xong vẫn gãy ở bước link đúng lỗi này.
clang++ -std=gnu++17 -arch arm64 -arch arm64e \
  -isysroot "$SDK" \
  -miphoneos-version-min=15.0 \
  -dynamiclib -fobjc-arc \
  -framework UIKit -framework Foundation -framework CoreGraphics \
  -install_name @executable_path/Frameworks/AbsolumMod.dylib \
  -o AbsolumMod.dylib AbsolumMod.mm
echo "OK: AbsolumMod.dylib"
file AbsolumMod.dylib
