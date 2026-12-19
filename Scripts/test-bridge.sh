#!/bin/bash
source "$(dirname "$0")/common.sh" || exit 1
export DEVELOPER_DIR="$xcode"
prepare_tests "$@"
xcrun swiftc -module-cache-path "$PWD/build/tests/cache" \
    Shared/Usage.swift Shared/Loopback.swift App/SnapshotServer.swift Tests/Bridge/main.swift \
    -o build/tests/BridgeTests
exec build/tests/BridgeTests "$@"
