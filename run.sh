#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

bash "${SCRIPT_DIR}/build.sh"
killall AntigravityFairyLights 2>/dev/null || true
sleep 0.3
open "${SCRIPT_DIR}/build/AntigravityFairyLights.app"
echo "Launched Antigravity Fairy Lights — look for 🎄 in your macOS menu bar."
