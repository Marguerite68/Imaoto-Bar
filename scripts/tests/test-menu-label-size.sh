#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BUILD_DIR="$PROJECT_DIR/.build/menu-label-test"
MODULE_CACHE_DIR="$BUILD_DIR/module-cache"
ARCHITECTURE="$(uname -m)"

mkdir -p "$MODULE_CACHE_DIR"

swiftc \
    -parse-as-library \
    -target "$ARCHITECTURE-apple-macosx14.2" \
    -vfsoverlay "$PROJECT_DIR/Resources/SwiftToolchainOverlay.yaml" \
    -module-cache-path "$MODULE_CACHE_DIR" \
    -o "$BUILD_DIR/MenuBarSizingHarness" \
    "$PROJECT_DIR/Sources/ImaotoBar"/{Core,Settings,AudioQuality}/*.swift \
    "$PROJECT_DIR/Sources/ImaotoBar/Infrastructure/AppleScriptRunner.swift" \
    "$PROJECT_DIR/Sources/ImaotoBar/Media"/{MediaProvider,NowPlayingManager}.swift \
    "$PROJECT_DIR/Sources/ImaotoBar/UI/StatusBar"/{StatusBarPresentation,MarqueeMetrics,MenuBarTemplateImageRenderer}.swift \
    "$PROJECT_DIR/Sources/ImaotoBar/UI/Components/AudioQualityBadgeAsset.swift" \
    "$PROJECT_DIR/Sources/ImaotoBar/UI/Details/DetailsPanelLayout.swift" \
    "$PROJECT_DIR/Tests/Interface/MenuBarSizingHarness.swift" \
    "$PROJECT_DIR/Tests/Media/AudioQualityChecks.swift"

"$BUILD_DIR/MenuBarSizingHarness"
