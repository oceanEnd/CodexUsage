#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--live" ) ]]; then
    echo "Usage: $0 [--live]" >&2
    exit 2
fi
if [[ -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
fi
mkdir -p build/tests
xcrun swiftc -module-cache-path "$PWD/build/tests/usage-cache" \
    Shared/Usage.swift App/CodexClient.swift Tests/Fixtures/MockServer.swift Tests/main.swift \
    -o build/tests/UsageTests
exec build/tests/UsageTests "$@"
