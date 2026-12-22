#!/bin/zsh
# Builds PromptEN.app
#   ./build.sh                         this Mac's architecture -> ./PromptEN.app
#   ARCHS="arm64 x86_64" ./build.sh    universal binary (what the GitHub release ships)
#   VERSION=1.3.0 ./build.sh           overrides the VERSION file
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="PromptEN"
BUNDLE_ID="com.local.prompten.translator"
MIN_MACOS="14.0"
VERSION="${VERSION:-$(tr -d '[:space:]' < "$SCRIPT_DIR/VERSION" 2>/dev/null || echo 1.3.0)}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git -C "$SCRIPT_DIR" rev-list --count HEAD 2>/dev/null || echo 1)}"
ARCHS="${ARCHS:-$(uname -m)}"
APP_BUNDLE="${APP_BUNDLE:-$SCRIPT_DIR/${APP_NAME}.app}"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

SOURCES=(MagpieDiscovery Models VoiceInput VoiceTrigger TextInjector APIClient HotkeyManager TranslatorViewModel
         BrandLogo DynamicIslandMascotView VoiceUI Views Updater ScreenshotOCR AppMain)
SOURCE_FILES=()
for s in $SOURCES; do SOURCE_FILES+=("$SCRIPT_DIR/Sources/$s.swift"); done

echo "==> PromptEN $VERSION ($BUILD_NUMBER) for: $ARCHS"
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

echo "==> Writing Info.plist..."
cat > "$CONTENTS_DIR/Info.plist" <<PLIST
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
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>PromptEN</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.productivity</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_MACOS}</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>MIT License</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>PromptEN 用麦克风做语音输入：你说中文，它把译文直接输入到当前输入框。</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>PromptEN 用系统语音识别把你说的话转成文字（装了离线语言包时全程在本机完成）。</string>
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

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
BINARIES=()
for arch in ${=ARCHS}; do
    echo "==> Compiling Swift sources ($arch, macOS $MIN_MACOS+)..."
    swiftc \
        -O \
        -swift-version 5 \
        -target "${arch}-apple-macos${MIN_MACOS}" \
        -framework AppKit \
        -framework SwiftUI \
        -framework Carbon \
        -framework Security \
        -framework AVFoundation \
        -framework Speech \
        -framework ApplicationServices \
        -framework Vision \
        "${SOURCE_FILES[@]}" \
        -o "$WORK_DIR/$APP_NAME-$arch"
    BINARIES+=("$WORK_DIR/$APP_NAME-$arch")
done
if (( ${#BINARIES[@]} > 1 )); then
    lipo -create "${BINARIES[@]}" -output "$MACOS_DIR/$APP_NAME"
else
    cp "${BINARIES[1]}" "$MACOS_DIR/$APP_NAME"
fi

echo "==> Signing (ad-hoc)..."
# A plain ad-hoc signature gets a new identity on every build, so macOS forgets the Accessibility
# and Microphone grants. Pinning the designated requirement to the bundle id keeps them.
if ! codesign --force --deep --sign - -r "=designated => identifier \"$BUNDLE_ID\"" "$APP_BUNDLE" 2>/dev/null; then
    codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "==> Done! Built: $APP_BUNDLE"
