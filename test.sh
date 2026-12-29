#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -swift-version 6 -parse-as-library -module-cache-path "$PWD/.build/cache" \
    -target arm64-apple-macosx15.0 Sources/Viewport.swift Tests/Checks.swift -o .build/checks
.build/checks

if [[ "${1:-}" == --media ]]; then
    if [[ $# != 2 || ! -f "$2" ]]; then
        echo "Usage: ./test.sh --media <image-or-video>" >&2
        exit 2
    fi
    scratch=$(mktemp -d "$PWD/.build/media.XXXXXX")
    trap 'rm -rf "$scratch"' EXIT
    swiftc -swift-version 6 -parse-as-library -O -whole-module-optimization \
        -module-cache-path "$PWD/.build/cache" -target arm64-apple-macosx15.0 \
        Sources/{Camera,DepthFrame,DepthStream,FieldOfView,FileOutput,GPU,Language,MediaInput,MediaPipeline}.swift \
        Sources/{MetricDepth,Metrics,ModelRunner,Models,Preprocess,Render,Resolution,Session,Turbo,Viewport,Worker}.swift \
        Tests/MediaCheck.swift -o "$scratch/check-media"
    "$scratch/check-media" "$2" "$scratch"
fi
