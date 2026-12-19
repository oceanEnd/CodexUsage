#!/bin/bash
source "$(dirname "$0")/common.sh" || exit 1
export DEVELOPER_DIR="$xcode"
[[ -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ]] ||
    fail "Set DEVELOPER_DIR to the Contents/Developer directory of a full Xcode installation."
command -v xcodegen >/dev/null || fail "XcodeGen is required. Install it with brew install xcodegen."

xcodegen generate
xcodebuild -project "$name.xcodeproj" -scheme "$name" \
    -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$PWD/build" build "$@"

widget="$app/Contents/PlugIns/${name}Widget.appex"
[[ -s "$app/Contents/Resources/AppIcon.icns" ]] || fail "The app icon is missing."
codesign --verify --strict "$widget"
codesign --verify --deep --strict "$app"
for bundle in "$app" "$widget"; do
    /usr/bin/plutil -lint "$bundle/Contents/Info.plist" \
        "$bundle/Contents/Resources/"{en,zh-Hans}.lproj/Localizable.strings
done
echo "Verified $app"
