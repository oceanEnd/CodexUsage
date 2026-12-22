#!/bin/bash
# Exercise the actual repair script with isolated bundles and a fake registry.
source "$(dirname "$0")/common.sh" || exit 1
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export HOME="$root/Test User"
bundle="$HOME/Applications/$name.app"
extension="$bundle/Contents/PlugIns/${name}Widget.appex"
mkdir -p "$root/Scripts" "$extension/Contents"
cp Scripts/{repair-widget,common}.sh "$root/Scripts/"
plutil -create xml1 "$bundle/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string "$identifier" "$bundle/Contents/Info.plist"
info="$extension/Contents/Info.plist"
plutil -create xml1 "$info"
plutil -insert CFBundleIdentifier -string "$widgetIdentifier" "$info"
plutil -insert CFBundleShortVersionString -string 1.0 "$info"
plutil -insert NSExtension -dictionary "$info"
plutil -insert NSExtension.NSExtensionPointIdentifier -string com.apple.widgetkit-extension "$info"

cat >> "$root/Scripts/common.sh" <<'STUB'
codesign() { [[ "$scenario" != unsigned ]]; }
sleep() { :; }
open() { echo open; }
pgrep() { [[ "$scenario" == running ]]; }
lsregister=register_host
register_host() { [[ "$*" == "-f $app" ]] || exit 1; echo host; }
pluginkit() {
    if [[ "$*" == "-a $widget" ]]; then
        echo add
        touch added
        return
    fi
    [[ "$*" == "-mv -i $widgetIdentifier" ]] || exit 1
    local tag=+ path=$widget
    case "$scenario" in
        absent) if [[ ! -f added ]]; then echo '  (no matches)'; return; fi ;;
        stale) if [[ ! -f added ]]; then path=/old/widget.appex; fi ;;
        disabled) tag=- ;;
        debugger) tag='!' ;;
        unknown) tag='?' ;;
        failed) return 1 ;;
        malformed) echo 'unexpected output'; return ;;
        unresolved) echo '  (no matches)'; return ;;
    esac
    printf '%s    %s(1.0)\tUUID\tDATE\t%s\n (1 plug-in)\n' "$tag" "$widgetIdentifier" "$path"
}
STUB

check() {
    local expected=$2 result
    rm -f "$root/added"
    result=$(scenario=$1 "$root/Scripts/repair-widget.sh" "${@:3}")
    [[ $(echo "$result" | grep -E '^(host|add|open)$' || :) == "$expected" ]] ||
        fail "Unexpected actions for $1 ($result)"
}
check current open
check running ''
check current host --installed
check absent $'host\nadd\nopen'
check stale $'host\nadd' --installed
for mode in disabled debugger unknown; do check "$mode" '' --installed; done
for mode in unsigned failed malformed unresolved; do
    if scenario=$mode "$root/Scripts/repair-widget.sh" --installed >/dev/null 2>&1; then
        fail "Unexpected success for $mode"
    fi
done
echo "PASS widget registration, stale paths, user choices and failure handling"
