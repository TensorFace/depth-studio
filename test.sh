#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -swift-version 6 -parse-as-library -module-cache-path "$PWD/.build/cache" \
    -target arm64-apple-macosx15.0 Sources/Viewport.swift Tests/Checks.swift -o .build/checks
.build/checks
