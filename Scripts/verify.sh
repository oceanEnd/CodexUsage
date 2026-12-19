#!/bin/bash
# Offline checks. Do not start the app or query a signed-in account.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
for script in Scripts/*.sh; do /bin/bash -n "$script"; done
for strings in Shared/*.lproj/Localizable.strings; do plutil -lint "$strings"; done
./Scripts/test.sh
./Scripts/test-bridge.sh
./Scripts/build.sh -quiet
