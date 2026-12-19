#!/bin/bash
# Re-register exactly one copy. Prefer the installed bundle.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$HOME/Applications/CodexUsage.app"
if [[ ! -d "$app" ]]; then
    ./Scripts/build.sh -quiet
    app="$PWD/build/Build/Products/Release/CodexUsage.app"
fi
widget="$app/Contents/PlugIns/CodexUsageWidget.appex"
codesign --verify --deep --strict "$app"
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$widget/Contents/Info.plist")" == com.yan.CodexUsage.Widget ]]
pluginkit -a "$widget"
pluginkit -e use -i com.yan.CodexUsage.Widget
open "$app"
pluginkit -m -v -i com.yan.CodexUsage.Widget
