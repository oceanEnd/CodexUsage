#!/bin/bash
# Explicit opt-in only. Build and verify before touching the installed copy.
set -euo pipefail
cd "$(dirname "$0")/.."
name=CodexUsage
identifier=com.yan.CodexUsage
app="$PWD/build/Build/Products/Release/$name.app"
dest="$HOME/Applications/$name.app"
if pgrep -x "$name" >/dev/null; then
    echo "Quit $name from the menu bar before installing." >&2
    exit 1
fi
if [[ -L "$dest" ]] || { [[ -e "$dest" ]] && [[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$dest/Contents/Info.plist" 2>/dev/null || true)" != "$identifier" ]]; }; then
    echo "Refusing to replace an unknown application or symlink at $dest." >&2
    exit 1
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
