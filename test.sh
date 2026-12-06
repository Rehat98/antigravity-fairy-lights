#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

OUT_BIN="/tmp/antigravity-fairy-lights-tests"
swiftc -parse-as-library \
  PhysicsEngine.swift \
  SoundSynth.swift \
  WindowTracker.swift \
  HotkeyManager.swift \
  OverlayView.swift \
  PhysicsEngineTests.swift \
  -o "$OUT_BIN"

"$OUT_BIN"
