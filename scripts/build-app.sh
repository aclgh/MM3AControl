#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="MM3AControl"
DISPLAY_NAME="MM3A Control"
BUNDLE_ID="com.aclgh.MM3AControl"
VERSION="1.1.0"
BUILD_NUMBER="2"

echo "==> Building release binary..."
swift build -c release
BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"

APP_DIR="$ROOT_DIR/build/${APP_NAME}.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

echo "==> Generating vector SVG icon assets..."
swift "$ROOT_DIR/scripts/generate-icons.swift" "$ROOT_DIR/Resources"

ICTOOL="/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
if [ -x "$ICTOOL" ]; then
  echo "==> Rendering AppIcon-Light.png and AppIcon-Dark.png via ictool..."
  "$ICTOOL" "$ROOT_DIR/Resources/AppIcon.icon" \
    --export-image \
    --output-file "$ROOT_DIR/Resources/AppIcon-Light.png" \
    --platform macOS --rendition Default --width 256 --height 256 --scale 2 >/dev/null
  "$ICTOOL" "$ROOT_DIR/Resources/AppIcon.icon" \
    --export-image \
    --output-file "$ROOT_DIR/Resources/AppIcon-Dark.png" \
    --platform macOS --rendition Dark --width 256 --height 256 --scale 2 >/dev/null
fi

echo "==> Compiling AppIcon.icon via actool..."
PARTIAL_PLIST="$ROOT_DIR/build/assetcatalog_generated_info.plist"
rm -f "$PARTIAL_PLIST"
HAS_ASSETS_CAR=false
if xcrun actool \
  --compile "$RES_DIR" \
  --platform macosx \
  --minimum-deployment-target 14.0 \
  --app-icon AppIcon \
  --output-partial-info-plist "$PARTIAL_PLIST" \
  "$ROOT_DIR/Resources/AppIcon.icon"; then
  if [ -f "$RES_DIR/Assets.car" ]; then
    HAS_ASSETS_CAR=true
  fi
else
  echo "Warning: actool failed to compile AppIcon.icon (likely Xcode < 26); falling back to AppIcon.icns." >&2
fi
rm -f "$PARTIAL_PLIST"

if [ "$HAS_ASSETS_CAR" = false ]; then
  echo "Warning: Assets.car was not generated; using fallback AppIcon.icns." >&2
fi

if [ ! -s "$RES_DIR/AppIcon.icns" ]; then
  echo "==> Generating fallback AppIcon.icns via iconutil..."
  ICONSET_DIR="$ROOT_DIR/build/AppIcon.iconset"
  rm -rf "$ICONSET_DIR"
  mkdir -p "$ICONSET_DIR"
  for spec in \
    "icon_16x16.png:16" \
    "icon_16x16@2x.png:32" \
    "icon_32x32.png:32" \
    "icon_32x32@2x.png:64" \
    "icon_128x128.png:128" \
    "icon_128x128@2x.png:256" \
    "icon_256x256.png:256" \
    "icon_256x256@2x.png:512" \
    "icon_512x512.png:512" \
    "icon_512x512@2x.png:1024"; do
    name="${spec%%:*}"
    px="${spec##*:}"
    sips -s format png -z "$px" "$px" "$ROOT_DIR/Resources/AppIcon-Light.png" --out "$ICONSET_DIR/$name" >/dev/null
  done
  iconutil -c icns "$ICONSET_DIR" -o "$RES_DIR/AppIcon.icns"
  rm -rf "$ICONSET_DIR"
fi

cp "$ROOT_DIR/Resources/AppIcon-Light.png" "$RES_DIR/AppIcon-Light.png"
cp "$ROOT_DIR/Resources/AppIcon-Dark.png" "$RES_DIR/AppIcon-Dark.png"
cp "$ROOT_DIR/Resources/MenuBarMM3A.svg" "$RES_DIR/MenuBarMM3A.svg"

echo "==> Validating and copying localizations..."
for lang in en zh-Hans; do
  SRC_LPROJ="$ROOT_DIR/Resources/Localization/${lang}.lproj"
  plutil -lint "$SRC_LPROJ/Localizable.strings" >/dev/null
  cp -R "$SRC_LPROJ" "$RES_DIR/"
done

echo "==> Writing Info.plist..."
ICON_NAME_PLIST=""
if [ "$HAS_ASSETS_CAR" = true ]; then
  ICON_NAME_PLIST=$'\n    <key>CFBundleIconName</key>\n    <string>AppIcon</string>'
fi
cat > "$CONTENTS_DIR/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>zh-Hans</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>${ICON_NAME_PLIST}
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

SIGN_ID="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development:/{print $2; exit}')}"
if [ -z "$SIGN_ID" ]; then SIGN_ID="-"; fi
echo "==> Code signing with: $SIGN_ID"
codesign --force --deep --sign "$SIGN_ID" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
touch "$APP_DIR"

echo "Done: $APP_DIR"
