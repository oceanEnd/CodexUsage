#!/bin/bash
# Explicit opt-in only. Build and verify before touching the installed copy.
source "$(dirname "$0")/common.sh" || exit 1
dest="$HOME/Applications/$name.app"
pgrep -x "$name" >/dev/null && fail "Quit $name from the menu bar before installing."
plist="$dest/Contents/Info.plist"
if [[ -L "$dest" || ( -e "$dest" &&
    "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$plist" 2>/dev/null)" != "$identifier" ) ]]; then
    fail "Refusing to replace an unknown application or symlink at $dest."
fi
./Scripts/build.sh -quiet
mkdir -p "$HOME/Applications"
stage="$(mktemp -d "$HOME/Applications/.$name.XXXXXXXX")"
ditto "$app" "$stage/$name.app"
codesign --verify --deep --strict "$stage/$name.app"

# Replace the entire bundle, so an upgrade cannot retain removed resources.
if [[ -d "$dest" ]]; then mv "$dest" "$stage/previous.app"; fi
if ! mv "$stage/$name.app" "$dest"; then
    if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$dest"; fi
    exit 1
fi
if [[ -d "$stage/previous.app" ]]; then rm -rf "$stage/previous.app"; fi
rmdir "$stage"
open "$dest"
echo "Installed $dest"
