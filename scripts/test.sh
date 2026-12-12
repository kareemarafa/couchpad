#!/bin/bash
# Runs the Swift and Python test suites.
# SwiftPM's macro plugins break when the project path contains spaces, so
# Swift builds through a space-free symlink in a temp directory.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${TMPDIR:-/tmp}/couchpad-work"
mkdir -p "$WORK"
ln -sfn "$ROOT" "$WORK/src"

echo "== Swift tests"
SDK_26="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
if [ -z "${SDKROOT:-}" ] && [ -d "$SDK_26" ]; then export SDKROOT="$SDK_26"; fi
(cd "$WORK/src" && swift test --scratch-path "$WORK/build")

echo "== Python tests"
VENV="$WORK/pyvenv"
[ -x "$VENV/bin/python" ] || python3 -m venv "$VENV"
"$VENV/bin/pip" install --quiet --disable-pip-version-check -r "$ROOT/helper/requirements.txt" pytest
(cd "$ROOT/helper" && "$VENV/bin/python" -m pytest -q tests)
