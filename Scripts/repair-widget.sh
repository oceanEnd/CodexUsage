#!/bin/bash
# Manual repair prefers the installed app. The installer must never fall back to a build.
source "$(dirname "$0")/common.sh" || exit 1
[[ $# == 0 || ( $# == 1 && $1 == --installed ) ]] || fail "Usage: $0 [--installed]" 2
installed="$HOME/Applications/$name.app"
if [[ -e "$installed" || -L "$installed" || $# != 0 ]]; then
    app="$installed"
else
    ./Scripts/build.sh -quiet
fi
widget="$app/Contents/PlugIns/${name}Widget.appex"
[[ -d "$widget" && ! -L "$app" && ! -L "$app/Contents/PlugIns" && ! -L "$widget" ]] ||
    fail "Missing widget or unexpected symlink in $app."
codesign --verify --deep --strict "$app"
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist"; }
[[ "$(plist "$app" CFBundleIdentifier)" == "$identifier" &&
   "$(plist "$widget" CFBundleIdentifier)" == "$widgetIdentifier" &&
   "$(plist "$widget" NSExtension:NSExtensionPointIdentifier)" == com.apple.widgetkit-extension ]] ||
    fail "Unexpected app or widget identity in $app."
version=$(plist "$widget" CFBundleShortVersionString)

# Match the selected copy, not a superseded build returned by -A or -D.
status() {
    local result entry
    result=$(LC_ALL=C pluginkit -mv -i "$widgetIdentifier") || fail "PlugInKit query failed."
    entry=${result%%$'\n'*}
    case "$entry" in
        ""|*" (no matches)") echo missing ;;
        [-!?=]*) echo protected ;;  # disabled, debugger, unknown or superseded
        *"$widgetIdentifier($version)"$'\t'*$'\t'"$widget") echo current ;;
        *"$widgetIdentifier("*$'\t'*) echo stale ;;
        *) fail "Unexpected PlugInKit reply for $widgetIdentifier." ;;
    esac
}

state=$(status)
# A bundle swap may change the executable even when the version string is unchanged.
if [[ "$state" != protected && ( "$state" != current || $# != 0 ) ]]; then
    "$lsregister" -f "$app"
    state=$(status)
    if [[ "$state" == missing || "$state" == stale ]]; then
        pluginkit -a "$widget"
        for delay in 0 0.2 0.5 1 2; do
            sleep "$delay"
            state=$(status)
            [[ "$state" == current || "$state" == protected ]] && break
        done
    fi
fi
case "$state" in
    current) echo "Verified $widgetIdentifier ($version) in $app" ;;
    protected) echo "Preserved the existing PlugInKit selection for $widgetIdentifier." ;;
    *) fail "Could not verify the selected widget at $widget." ;;
esac
if [[ $# == 0 ]] && ! pgrep -x "$name" >/dev/null; then open -g "$app"; fi
