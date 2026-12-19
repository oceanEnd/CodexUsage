#!/bin/bash
source "$(dirname "$0")/common.sh" || exit 1
[[ ! -d "$xcode" ]] || export DEVELOPER_DIR="$xcode"
prepare_tests "$@"
xcrun swiftc -module-cache-path "$PWD/build/tests/usage-cache" \
    Shared/Usage.swift App/CodexClient.swift Tests/Fixtures/MockServer.swift Tests/main.swift \
    -o build/tests/UsageTests
exec build/tests/UsageTests "$@"
