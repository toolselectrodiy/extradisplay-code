#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
MODULE_CACHE="$ROOT_DIR/.build/ModuleCache"
PREVIEW_BIN="/tmp/extradisplay-tesla-preview"
SDKROOT_VALUE="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"

mkdir -p "$MODULE_CACHE"

env \
  CLANG_MODULE_CACHE_PATH="$MODULE_CACHE" \
  SWIFTPM_MODULECACHE_OVERRIDE="$MODULE_CACHE" \
  SDKROOT="$SDKROOT_VALUE" \
  swiftc \
    "$ROOT_DIR/Sources/ExtraDisplay/StreamingConfiguration.swift" \
    "$ROOT_DIR/Sources/ExtraDisplay/TeslaPage.swift" \
    "$ROOT_DIR/preview_tesla_page.swift" \
    -o "$PREVIEW_BIN"

"$PREVIEW_BIN"
open /tmp/extradisplay-tesla-preview.html
