#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./Scripts/build.sh -quiet
open "$PWD/build/Build/Products/Release/CodexUsage.app"
