#!/bin/bash
source "$(dirname "$0")/common.sh" || exit 1
export DEVELOPER_DIR="$xcode"
[[ -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ]] ||
    fail "Set DEVELOPER_DIR to the Contents/Developer directory of a full Xcode installation."
command -v xcodegen >/dev/null || fail "XcodeGen is required. Install it with brew install xcodegen."

widget="$app/Contents/PlugIns/${name}Widget.appex"

# Xcode registers the build product even without opening it. When an installed
# widget was selected, do not leave a staging copy competing with it.
forget_staging_copy() {
    local copies
    [[ -d "$app" && ! "$app" -ef "$installed" ]] || return 0
    copies=$(pluginkit -mADv -i "$widgetIdentifier")
    if [[ "$copies" == *$'\t'"$widget"$'\n'* ]]; then
        "$lsregister" -u "$app"
    fi
}

if [[ ${1:-} == --staged ]]; then
    shift
    installed="$HOME/Applications/$name.app"
    if [[ -d "$installed" && ! "$installed" -ef "$app" ]]; then
        selected=$(pluginkit -mv -i "$widgetIdentifier")
        if [[ "$selected" == *$'\t'"$installed/Contents/PlugIns/"* ]]; then
            trap forget_staging_copy EXIT
        fi
    fi
fi

xcodegen generate
xcodebuild -project "$name.xcodeproj" -scheme "$name" \
    -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$PWD/build" build "$@"

[[ -s "$app/Contents/Resources/AppIcon.icns" ]] || fail "The app icon is missing."
helper="$app/Contents/Helpers/${name}WidgetCheck"
[[ -x "$helper" ]] || fail "The widget registration helper is missing."
codesign --verify --strict -R="identifier \"$identifier.widget-check\"" "$helper"
codesign --verify --strict "$widget"
codesign --verify --deep --strict "$app"
for bundle in "$app" "$widget"; do
    /usr/bin/plutil -lint "$bundle/Contents/Info.plist" \
        "$bundle/Contents/Resources/"{en,zh-Hans}.lproj/Localizable.strings
done
echo "Verified $app"
