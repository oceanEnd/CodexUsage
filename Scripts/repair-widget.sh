#!/bin/bash
# Re-register exactly one copy. Prefer the installed bundle.
source "$(dirname "$0")/common.sh" || exit 1
installed="$HOME/Applications/$name.app"
if [[ -d "$installed" ]]; then
    app="$installed"
else
    ./Scripts/build.sh -quiet
fi
widget="$app/Contents/PlugIns/${name}Widget.appex"
codesign --verify --deep --strict "$app"
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$widget/Contents/Info.plist")" == "$identifier.Widget" ]]
pluginkit -a "$widget"
pluginkit -e use -i "$identifier.Widget"
open "$app"
pluginkit -m -v -i "$identifier.Widget"
