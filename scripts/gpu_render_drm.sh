#!/usr/bin/env bash
# Check that the GPU of the phone renders in hardware: GL_RENDERER must say FD512.
# Needs glmark2 on the phone and a free panel (text console, no kiosk running).
# Uses the phone from your config (PHONE_SSH).
set -euo pipefail
exec "$(dirname "${BASH_SOURCE[0]}")/../dev.sh" ssh '
command -v glmark2-es2-drm >/dev/null || { echo "glmark2 is missing: sudo apk add glmark2"; exit 1; }
glmark2-es2-drm -b build:duration=2.0 2>&1 | grep -E "GL_RENDERER|Score|Error"'
