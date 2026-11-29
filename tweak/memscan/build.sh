#!/bin/bash
# Build AbsolumMem.dylib tren macOS co Xcode: bash tweak/memscan/build.sh
set -e
cd "$(dirname "$0")"
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
clang++ -std=gnu++17 -arch arm64 -arch arm64e \
  -isysroot "$SDK" -miphoneos-version-min=15.0 \
  -dynamiclib -fobjc-arc \
  -framework UIKit -framework Foundation -framework CoreGraphics \
  -install_name @executable_path/Frameworks/AbsolumMem.dylib \
  -o AbsolumMem.dylib AbsolumMem.mm
echo "OK: AbsolumMem.dylib"
file AbsolumMem.dylib
