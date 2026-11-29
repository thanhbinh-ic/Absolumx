#!/bin/bash
# Build AbsolumProbe.dylib tren macOS co Xcode. Chay: bash tweak/probe/build.sh
set -e
cd "$(dirname "$0")"
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
clang++ -std=gnu++17 -arch arm64 -arch arm64e \
  -isysroot "$SDK" -miphoneos-version-min=15.0 \
  -dynamiclib -fobjc-arc \
  -framework UIKit -framework Foundation -framework CoreGraphics \
  -install_name @executable_path/Frameworks/AbsolumProbe.dylib \
  -o AbsolumProbe.dylib AbsolumProbe.mm
echo "OK: AbsolumProbe.dylib"
file AbsolumProbe.dylib
