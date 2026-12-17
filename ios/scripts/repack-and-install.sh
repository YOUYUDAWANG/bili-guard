#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
IPA_IN="${1:-}"
DYLIB_PATH="${DYLIB_PATH:-$ROOT_DIR/ios/build/libBiliGuard.dylib}"
PROFILE_PATH="${PROFILE_PATH:-}"
XCENT_PATH="${XCENT_PATH:-}"
SIGN_ID="${SIGN_ID:-}"
BUNDLE_ID="${BUNDLE_ID:-tv.danmaku.bilianime.mapp}"
DEVICE_ID="${DEVICE_ID:-}"

if [[ -z "$IPA_IN" || ! -f "$IPA_IN" ]]; then
  echo "Usage: SIGN_ID=<codesign-hash> PROFILE_PATH=<.mobileprovision> [DEVICE_ID=<udid>] $0 /path/to/input.ipa"
  exit 1
fi
if [[ -z "$SIGN_ID" || -z "$PROFILE_PATH" || ! -f "$PROFILE_PATH" ]]; then
  echo "Error: SIGN_ID and PROFILE_PATH are required. Find SIGN_ID via: security find-identity -v -p codesigning"
  exit 1
fi

WORK_DIR="$ROOT_DIR/.build-cache/repack"
OUT_IPA="$ROOT_DIR/.build-cache/BiliBiliMApp_8.89.0_BiliGuard.ipa"

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"

echo "[1/6] Unpacking $IPA_IN ..."
unzip -q "$IPA_IN" -d "$WORK_DIR"
APP_DIR="$WORK_DIR/Payload/BiliBiliMD.app"
BIN_PATH="$APP_DIR/bili-universal"

echo "[2/6] Updating Info.plist -> $BUNDLE_ID ..."
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Delete :UISupportedDevices" "$APP_DIR/Info.plist" 2>/dev/null || true

echo "[3/6] Copying & injecting libBiliGuard.dylib ..."
cp -f "$DYLIB_PATH" "$APP_DIR/Frameworks/libBiliGuard.dylib"
python3 "$ROOT_DIR/ios/scripts/inject_dylib.py" "$BIN_PATH" "@executable_path/Frameworks/libBiliGuard.dylib"

echo "[4/6] Embedding provisioning profile & preparing entitlements ..."
cp -f "$PROFILE_PATH" "$APP_DIR/embedded.mobileprovision"
ENT_PLIST="$WORK_DIR/entitlements.plist"
if [[ -f "$XCENT_PATH" ]]; then
  cp -f "$XCENT_PATH" "$ENT_PLIST"
else
  security cms -D -i "$PROFILE_PATH" | plutil -extract Entitlements xml1 -o "$ENT_PLIST" -
fi

echo "[5/6] Signing Frameworks & BiliBiliMD.app ..."
find "$APP_DIR" -name "_CodeSignature" -type d -exec rm -rf {} + 2>/dev/null || true

# Sign all .dylib inside Frameworks
find "$APP_DIR/Frameworks" -maxdepth 2 -name "*.dylib" -type f | while read -r dylib; do
  codesign --force --sign "$SIGN_ID" --timestamp=none "$dylib"
done

# Sign all .framework bundles inside Frameworks
find "$APP_DIR/Frameworks" -maxdepth 2 -name "*.framework" -type d | while read -r fw; do
  codesign --force --sign "$SIGN_ID" --timestamp=none "$fw"
done

# Sign main app bundle with entitlements
codesign --force --sign "$SIGN_ID" --entitlements "$ENT_PLIST" --timestamp=none --generate-entitlement-der "$APP_DIR"

echo "[verify] codesign --verify --deep --strict ..."
codesign --verify --deep --strict "$APP_DIR"
otool -L "$BIN_PATH" | tail -n 5

echo "[pack] Creating $OUT_IPA ..."
(cd "$WORK_DIR" && zip -qry "$OUT_IPA" Payload)
ls -lh "$OUT_IPA"

if [[ "${SKIP_INSTALL:-0}" != "1" && -n "$DEVICE_ID" ]]; then
  echo "[6/6] Installing wirelessly to iPhone ($DEVICE_ID) ..."
  xcrun devicectl device install app --device "$DEVICE_ID" "$APP_DIR"
else
  echo "[6/6] Skipping device install (set DEVICE_ID=<udid> to install via devicectl)."
fi
