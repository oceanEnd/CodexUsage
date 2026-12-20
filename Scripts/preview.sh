#!/bin/bash
# Render the production views with deterministic fixtures in both supported languages.
source "$(dirname "$0")/common.sh" || exit 1
export DEVELOPER_DIR="$xcode"
export TZ=UTC
bundle=build/preview/Render.app/Contents
binary="$bundle/MacOS/Render"
mkdir -p "$bundle/MacOS" "$bundle/Resources" build/preview/cache docs/images
cp -R Shared/*.lproj "$bundle/Resources/"
xcrun swiftc -module-cache-path build/preview/cache \
    Shared/Usage.swift Shared/UsageView.swift Shared/SingleQuotaView.swift Tests/Visual/main.swift -o "$binary"

# Isolate the Chinese render so only its composite image reaches docs/images.
(
    cd build/preview
    mkdir -p docs/images build
    Render.app/Contents/MacOS/Render -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
    cp docs/images/preview.png ../../docs/images/preview.zh-CN.png
)
"$binary" -AppleLanguages '(en)' -AppleLocale en_GB
