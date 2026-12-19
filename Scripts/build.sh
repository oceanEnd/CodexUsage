#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
if [[ ! -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ]]; then
    echo "Set DEVELOPER_DIR to the Contents/Developer directory of a full Xcode installation." >&2
    exit 1
fi
if ! command -v xcodegen >/dev/null; then
    echo "XcodeGen is required. Install it with brew install xcodegen." >&2
    exit 1
fi

name=CodexUsage
xcodegen generate
xcodebuild -project "$name.xcodeproj" -scheme "$name" \
    -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$PWD/build" build "$@"

app="$PWD/build/Build/Products/Release/$name.app"
widget="$app/Contents/PlugIns/${name}Widget.appex"
if [[ ! -s "$app/Contents/Resources/AppIcon.icns" ]]; then
    echo "The app icon is missing." >&2
    exit 1
fi
codesign --verify --strict "$widget"
codesign --verify --deep --strict "$app"
for bundle in "$app" "$widget"; do
    /usr/bin/plutil -lint "$bundle/Contents/Info.plist"
    for language in en zh-Hans; do
        /usr/bin/plutil -lint "$bundle/Contents/Resources/$language.lproj/Localizable.strings"
    done
done
echo "Verified $app"
