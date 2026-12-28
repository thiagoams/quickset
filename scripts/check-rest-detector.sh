#!/usr/bin/env bash
# Runs the heart-rate set detector through its scripted traces, off-device.
# No Xcode build, no Watch: just the detector source and the Swift toolchain.
#
#   ./scripts/check-rest-detector.sh
#
# It compiles Watch/IntelligentRestDetector.swift together with the runner in
# scripts/rest-detector-check/ and prints one line per case.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${TMPDIR:-/tmp}/quickset-rest-detector"
mkdir -p "$BUILD_DIR"

swiftc -D DEBUG \
  "$ROOT/Watch/IntelligentRestDetector.swift" \
  "$ROOT/scripts/rest-detector-check/main.swift" \
  -o "$BUILD_DIR/check"

"$BUILD_DIR/check"
