#!/usr/bin/env bash
# Runs the Watch workout log (sets, undo, numbers changed with the crown) off-device.
#
#   ./scripts/check-watch-log.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${TMPDIR:-/tmp}/quickset-watch-log"
mkdir -p "$BUILD_DIR"

swiftc \
  "$ROOT/App/Models.swift" \
  "$ROOT/Watch/IntelligentRestDetector.swift" \
  "$ROOT/Watch/WatchWorkoutLog.swift" \
  "$ROOT/scripts/watch-log-check/main.swift" \
  -o "$BUILD_DIR/check"

"$BUILD_DIR/check"
