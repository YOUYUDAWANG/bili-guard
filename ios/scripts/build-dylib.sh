#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
SRC_DIR="$ROOT_DIR/ios/BiliGuardKit/Sources"
OUT_DIR="$ROOT_DIR/ios/build"
mkdir -p "$OUT_DIR"

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
TARGET="arm64-apple-ios15.0"

echo "[1/3] Compiling Swift sources -> BiliGuardKit (arm64-apple-ios15.0)..."
xcrun swiftc \
  -sdk "$SDK_PATH" \
  -target "$TARGET" \
  -module-name BiliGuardKit \
  -emit-object \
  -emit-objc-header \
  -emit-objc-header-path "$OUT_DIR/BiliGuardKit-Swift.h" \
  -parse-as-library \
  -whole-module-optimization \
  -O \
  "$SRC_DIR/BiliGuardConfig.swift" \
  "$SRC_DIR/BiliGuardEngine.swift" \
  "$SRC_DIR/BiliSponsorBlockManager.swift" \
  "$SRC_DIR/BiliGuardUI.swift" \
  -o "$OUT_DIR/BiliGuardKitSwift.o"

echo "[2/3] Compiling ObjC hooks -> BiliGuardHooks.o..."
xcrun clang \
  -isysroot "$SDK_PATH" \
  -target "$TARGET" \
  -fobjc-arc \
  -fmodules \
  -I"$OUT_DIR" \
  -O2 \
  -c "$SRC_DIR/BiliGuardHooks.m" \
  -o "$OUT_DIR/BiliGuardHooks.o"

echo "[3/3] Linking libBiliGuard.dylib..."
SWIFT_LIB_DIR="$(dirname "$(xcrun --sdk iphoneos --find swiftc)")/../lib/swift/iphoneos"
xcrun clang \
  -isysroot "$SDK_PATH" \
  -target "$TARGET" \
  -dynamiclib \
  -install_name "@executable_path/Frameworks/libBiliGuard.dylib" \
  -L"$SWIFT_LIB_DIR" \
  -L/usr/lib/swift \
  -Wl,-rpath,/usr/lib/swift \
  -Wl,-rpath,@executable_path/Frameworks \
  -framework Foundation \
  -framework UIKit \
  -framework CoreGraphics \
  -framework QuartzCore \
  -lobjc \
  "$OUT_DIR/BiliGuardKitSwift.o" \
  "$OUT_DIR/BiliGuardHooks.o" \
  -o "$OUT_DIR/libBiliGuard.dylib"

echo "Built: $OUT_DIR/libBiliGuard.dylib"
ls -lh "$OUT_DIR/libBiliGuard.dylib"
otool -L "$OUT_DIR/libBiliGuard.dylib" | head -n 20
