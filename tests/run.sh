#!/bin/bash
# Runs every test. The integration test needs `qs` (Quickshell) and a Wayland session; it shows no window.
cd "$(dirname "$0")" || exit 1
rc=0
./connectors.sh || rc=1
./update.sh || rc=1
echo
if command -v qs >/dev/null 2>&1 && [ -n "$WAYLAND_DISPLAY" ]; then ./integration.sh || rc=1; else echo "integration test skipped (needs qs and a Wayland session)"; fi
exit $rc
