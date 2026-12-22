#!/bin/bash
# Only an explicit enable installs a per-user job. The executable lives inside
# the installed app so upgrades and rollbacks update the helper with its host.
source "$(dirname "$0")/common.sh" || exit 1
[[ $# == 1 && $1 =~ ^(enable|disable|status)$ ]] || fail "Usage: $0 enable|disable|status" 2
umask 077
label="$identifier.widget-check"
domain="gui/$(id -u)"
installed="$HOME/Applications/$name.app"
helper="$installed/Contents/Helpers/${name}WidgetCheck"
plist="$HOME/Library/LaunchAgents/$label.plist"
state="$HOME/Library/Application Support/$label"
report="$state/last-check.txt"

# Refuse to replace or unload a different job, including a hand-edited plist.
tmp=$(mktemp -d)
spec="$tmp/$label.plist"
trap 'rm -f "$spec"; rmdir "$tmp"' EXIT
plutil -create xml1 "$spec"
plutil -insert Label -string "$label" "$spec"
plutil -insert ProgramArguments -array "$spec"
plutil -insert ProgramArguments.0 -string "$helper" "$spec"
plutil -insert LimitLoadToSessionType -string Aqua "$spec"
plutil -insert RunAtLoad -bool true "$spec"
plutil -insert KeepAlive -bool false "$spec"
plutil -insert ProcessType -string Background "$spec"

configured=false
if [[ -e "$plist" || -L "$plist" ]]; then
    [[ -f "$plist" && ! -L "$plist" ]] && cmp -s "$spec" "$plist" ||
        fail "Unexpected login job at $plist. Left unchanged."
    configured=true
fi
loaded=false
if job=$(launchctl print "$domain/$label" 2>/dev/null); then
    [[ "$configured" == true && "$job"$'\n' == *"program = $helper"$'\n'* ]] ||
        fail "Another job uses $label. Left unchanged."
    loaded=true
fi

case "$1" in
    enable)
        [[ -x "$helper" && ! -L "$installed" && ! -L "$installed/Contents" &&
           ! -L "$installed/Contents/Helpers" && ! -L "$helper" && ! -L "$state" ]] ||
            fail "Install the current app in ~/Applications before enabling login checks."
        codesign --verify --deep --strict -R="identifier \"$identifier\"" "$installed"
        codesign --verify --strict -R="identifier \"$label\"" "$helper"
        mkdir -p "$state" "$HOME/Library/LaunchAgents"
        if ! $loaded; then
            if ! $configured; then
                # Create exclusively, even if another installer is running.
                (set -C; cat "$spec" > "$plist")
            fi
            if ! launchctl bootstrap "$domain" "$plist"; then
                if ! $configured && cmp -s "$spec" "$plist"; then rm -f "$plist"; fi
                fail "Could not load $label. Check Login Items in System Settings."
            fi
        fi
        echo "Enabled $name widget checks at login."
        ;;
    status)
        if $loaded; then echo "Enabled for $name."
        elif $configured; then echo "Configured but not loaded. Check Login Items in System Settings."
        else echo "Disabled for $name."; fi
        if [[ -f "$report" && ! -L "$state" && ! -L "$report" ]]; then
            echo "Last check (UTC)"
            tail -n 3 "$report"
        fi
        ;;
    disable)
        if $loaded; then launchctl bootout "$domain" "$plist"; fi
        if $configured; then rm -f "$plist"; fi
        if [[ -d "$state" && ! -L "$state" ]]; then
            rm -f "$report"
            rmdir "$state" 2>/dev/null || true
        fi
        echo "Disabled $name widget checks at login."
        ;;
esac
