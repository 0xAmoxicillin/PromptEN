#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="PromptEN"
APP_BUNDLE="$SCRIPT_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Cleaning previous build..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

echo "==> Writing Info.plist..."
cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>PromptEN</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleExecutable</key>
    <string>PromptEN</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.prompten.translator</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>PromptEN</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
</dict>
</plist>
PLIST

echo "==> Copying app icon..."
if [[ ! -f "$SCRIPT_DIR/Assets/AppIcon.icns" ]]; then
    echo "==> AppIcon.icns missing, regenerating from Assets/make_app_icon.swift..."
    swift "$SCRIPT_DIR/Assets/make_app_icon.swift" "$SCRIPT_DIR/Assets"
fi
cp "$SCRIPT_DIR/Assets/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"

echo "==> Compiling Swift sources..."
swiftc \
    -O \
    -swift-version 5 \
    -framework AppKit \
    -framework SwiftUI \
    -framework Carbon \
    -framework Security \
    "$SCRIPT_DIR/Sources/MagpieDiscovery.swift" \
    "$SCRIPT_DIR/Sources/Models.swift" \
    "$SCRIPT_DIR/Sources/APIClient.swift" \
    "$SCRIPT_DIR/Sources/HotkeyManager.swift" \
    "$SCRIPT_DIR/Sources/TranslatorViewModel.swift" \
    "$SCRIPT_DIR/Sources/BrandLogo.swift" \
    "$SCRIPT_DIR/Sources/DynamicIslandMascotView.swift" \
    "$SCRIPT_DIR/Sources/Views.swift" \
    "$SCRIPT_DIR/Sources/AppMain.swift" \
    -o "$MACOS_DIR/$APP_NAME"

echo "==> Ad-hoc signing app bundle..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Done! Built: $APP_BUNDLE"
