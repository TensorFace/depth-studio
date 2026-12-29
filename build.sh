#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
build="$PWD/.build"
mkdir -p "$build"
stage=$(mktemp -d "$build/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Depth Studio.app"
contents="$app/Contents"
resources="$contents/Resources"
mkdir -p "$contents/MacOS" "$resources"
plutil -lint Resources/Info.plist Resources/*.lproj/*.strings
cp Resources/Info.plist "$contents/"
cp -R Resources/Studio.icns Resources/*.lproj Licenses LICENSE NOTICE.md "$resources/"
swiftc -swift-version 6 -parse-as-library -whole-module-optimization -O \
    -module-cache-path "$build/cache" -target arm64-apple-macosx15.0 \
    Sources/*.swift -o "$contents/MacOS/DepthStudio"
codesign --force -s - "$app"
codesign --verify --strict --verbose=2 "$app"
if [[ -e "$build/Depth Studio.app" ]]; then
    mv "$build/Depth Studio.app" "$stage/previous.app"
fi
mv "$app" "$build/Depth Studio.app"
printf 'Built %s\n' "$build/Depth Studio.app"
