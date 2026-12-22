#!/bin/bash
# Explicit opt-in only. Build and verify before touching the installed copy.
source "$(dirname "$0")/common.sh" || exit 1
[[ $# == 0 || ( $# == 1 && $1 == --with-widget-login ) ]] || fail "Usage: $0 [--with-widget-login]" 2
dest="$HOME/Applications/$name.app"

check_identity() {
    local plist="$1/Contents/Info.plist"
    [[ -d "$1" && ! -L "$1" &&
       "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$plist" 2>/dev/null)" == "$identifier" ]] ||
        fail "Refusing an unknown application or symlink at $1."
}

check_destination() {
    if pgrep -x "$name" >/dev/null; then fail "Quit $name from the menu bar before installing."; fi
    mode=create
    if [[ -e "$dest" || -L "$dest" ]]; then
        check_identity "$dest"
        mode=swap
    fi
}

check_destination
./Scripts/build.sh --staged -quiet
mkdir -p "$HOME/Applications"
stage="$(mktemp -d "$HOME/Applications/.$name.XXXXXXXX")"
incoming="$stage/$name.app"
trap 'rm -rf "$stage"' EXIT
xcrun clang Scripts/rename-bundle.c -o "$stage/rename"
ditto "$app" "$incoming"
check_identity "$incoming"
codesign --verify --deep --strict "$incoming"
candidate="$(stat -f %i "$incoming")"
check_destination

# Keep the installed path present throughout an update. After a swap the
# staging directory holds the old app, so preserve it on interruption.
trap 'if [[ "$(stat -f %i "$incoming" 2>/dev/null)" == "$candidate" ]]; then rm -rf "$stage"; fi' EXIT
"$stage/rename" "$mode" "$incoming" "$dest"
if [[ "$mode" == swap ]]; then check_identity "$incoming"; fi
if ! ./Scripts/repair-widget.sh --installed; then
    [[ "$(stat -f %i "$dest")" == "$candidate" ]] || fail "Destination changed. Inspect $stage."
    "$stage/rename" "$mode" "$dest" "$incoming" || fail "Rollback failed. Inspect $stage."
    if [[ "$mode" == swap ]]; then
        ./Scripts/repair-widget.sh --installed || fail "Restored $dest but could not register its widget."
    fi
    fail "Widget registration failed. Installation rolled back."
fi
trap - EXIT
rm -rf "$stage"
echo "Installed $dest"
open "$dest"
if [[ $# == 1 ]]; then ./Scripts/widget-login.sh enable; fi
