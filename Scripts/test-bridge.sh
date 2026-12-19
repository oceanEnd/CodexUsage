#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--live" ) ]]; then
    echo "Usage: $0 [--live]" >&2
    exit 2
fi
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p build/tests
xcrun swiftc -module-cache-path "$PWD/build/tests/cache" \
    Shared/Usage.swift Shared/Loopback.swift App/SnapshotServer.swift Tests/Bridge/main.swift \
    -o build/tests/BridgeTests
exec build/tests/BridgeTests "$@"
