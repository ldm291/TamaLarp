#!/bin/bash
# Build MyMeets Mac (Swift Package) → TamaLarp.app → TamaLarp.dmg
# Chạy trên macOS (cần Xcode hoặc Command Line Tools có Swift 5.9+).
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="MyMeetsMac"
DISPLAY_NAME="TamaLarp"
BUNDLE_ID="local.mymeets.mac"
BUILD_DIR=".build/release"
APP_DIR="dist/$DISPLAY_NAME.app"
DMG_NAME="dist/TamaLarp.dmg"

echo "==> swift build -c release"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)"
EXECUTABLE="$BIN_PATH/$APP_NAME"
RESOURCE_BUNDLE="$BIN_PATH/${APP_NAME}_MyMeetsMac.bundle"

if [ ! -f "$EXECUTABLE" ]; then
    echo "Không tìm thấy binary tại $EXECUTABLE" >&2
    exit 1
fi

echo "==> Lắp $APP_DIR"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"
cp "Assets/AppIcon/TamaLarp.icns" "$APP_DIR/Contents/Resources/TamaLarp.icns"
cp "$EXECUTABLE" "$APP_DIR/Contents/MacOS/$APP_NAME"

# Bundle tài nguyên của Swift Package (chứa Resources/Assets) — Bundle.module sẽ tìm
# bundle này trong Contents/Resources của app.
if [ -d "$RESOURCE_BUNDLE" ]; then
    cp -R "$RESOURCE_BUNDLE" "$APP_DIR/Contents/Resources/"
else
    echo "Cảnh báo: không thấy resource bundle $RESOURCE_BUNDLE" >&2
fi

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIconFile</key>
    <string>TamaLarp</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleName</key>
    <string>$DISPLAY_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$DISPLAY_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>MyMeets Mac cần Bluetooth để kết nối với Tamagotchi Meets/On và gửi vật phẩm/nhân vật kết hôn.</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# Ký ad-hoc để Gatekeeper cho chạy cục bộ (không phải chữ ký Developer ID).
echo "==> codesign ad-hoc"
codesign --force --deep --sign - "$APP_DIR" || echo "Cảnh báo: codesign thất bại (vẫn có thể chạy bằng cách chuột phải → Open)."

echo "==> Tạo $DMG_NAME"
rm -f "$DMG_NAME"
hdiutil create -volname "$DISPLAY_NAME" -srcfolder "$APP_DIR" -ov -format UDZO "$DMG_NAME"

echo "Xong: $APP_DIR và $DMG_NAME"
