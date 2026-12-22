#!/bin/zsh
# macOS logic tests: compiles every source except AppMain.swift (it owns @main) with Tests/LogicTests.swift.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
SOURCES=(MagpieDiscovery Models VoiceInput VoiceTrigger TextInjector APIClient HotkeyManager TranslatorViewModel
         BrandLogo DynamicIslandMascotView VoiceUI Views Updater ScreenshotOCR)
FILES=()
for s in $SOURCES; do FILES+=("$ROOT/Sources/$s.swift"); done
echo "==> Compiling logic tests"
swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14.0" \
    -framework AppKit -framework SwiftUI -framework Carbon -framework Security \
    -framework AVFoundation -framework Speech -framework ApplicationServices -framework Vision \
    "${FILES[@]}" "$ROOT/Tests/LogicTests.swift" -o "$OUT/logic-tests"
echo "==> Running"
"$OUT/logic-tests"
