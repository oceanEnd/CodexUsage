set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
name=CodexUsage
identifier=com.yan.CodexUsage
widgetIdentifier=$identifier.Widget
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
app="$PWD/build/Build/Products/Release/$name.app"
xcode="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

fail() {
    echo "$1" >&2
    exit "${2:-1}"
}

prepare_tests() {
    [[ $# == 0 || ( $# == 1 && "$1" == --live ) ]] || fail "Usage: $0 [--live]" 2
    mkdir -p build/tests
}
