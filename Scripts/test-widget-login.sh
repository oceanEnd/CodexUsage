#!/bin/bash
# The real CLI runs against a temporary home and simulated launchd. No login
# item or widget is registered by the offline suite.
source "$(dirname "$0")/common.sh" || exit 1
mkdir -p build/tools
xcrun swiftc -module-cache-path "$PWD/build/ModuleCache.noindex" \
    WidgetCheck/WidgetCheck.swift Tests/WidgetCheck/main.swift -o build/tools/test-widget-login
build/tools/test-widget-login

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
mkdir "$sandbox/Scripts"
cp Scripts/{widget-login,common}.sh "$sandbox/Scripts/"
cd "$sandbox"
export HOME="$sandbox/Test User"
cat >> Scripts/common.sh <<'STUB'
codesign() { [[ ! -e unsigned ]]; }
launchctl() {
    case "$1" in
        print) [[ -e loaded ]] || return 1; echo "program = $helper" ;;
        bootstrap)
            [[ ! -e failed && ! -e loaded && "$3" == "$plist" ]] || return 1
            touch loaded ;;
        bootout) [[ -e loaded && "$3" == "$plist" ]] || return 1; rm loaded ;;
        *) exit 1 ;;
    esac
}
STUB

login_check() { ./Scripts/widget-login.sh "$@"; }
expect_failure() { if login_check "$@" >/dev/null 2>&1; then fail "Unexpected success for $*"; fi; }
label="$identifier.widget-check"
spec="$HOME/Library/LaunchAgents/$label.plist"
helper="$HOME/Applications/$name.app/Contents/Helpers/${name}WidgetCheck"
report="$HOME/Library/Application Support/$label/last-check.txt"
expect_failure enable
mkdir -p "$(dirname "$helper")"
touch "$helper" unsigned
chmod +x "$helper"
expect_failure enable
rm unsigned
touch failed
expect_failure enable
[[ ! -e "$spec" && ! -e loaded ]]
rm failed
login_check enable
login_check enable
[[ -f loaded && "$(plutil -extract ProgramArguments.0 raw -o - "$spec")" == "$helper" ]]
[[ "$(plutil -extract RunAtLoad raw -o - "$spec")" == true ]]
[[ "$(plutil -extract KeepAlive raw -o - "$spec")" == false ]]
echo present > "$report"
[[ $(login_check status) == *present* ]]
login_check disable
login_check disable
[[ -x "$helper" && ! -e loaded && ! -e "$spec" && ! -e "$report" ]]
echo unrelated > "$spec"
expect_failure enable
expect_failure disable
[[ $(cat "$spec") == unrelated ]]
echo "PASS opt-in launch job, bootstrap failure, status, disable and collision handling"
