#!/bin/bash
# Creates the Python runtime Couchpad's helper runs in:
#   ~/Library/Application Support/Couchpad/runtime
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RUNTIME="${COUCHPAD_RUNTIME:-$HOME/Library/Application Support/Couchpad/runtime}"
PYTHON="${PYTHON:-python3}"

"$PYTHON" -c 'import sys; assert sys.version_info >= (3, 10), "Python 3.10+ required"'
mkdir -p "$(dirname "$RUNTIME")"
[ -x "$RUNTIME/bin/python" ] || "$PYTHON" -m venv "$RUNTIME"
"$RUNTIME/bin/pip" install --quiet --disable-pip-version-check -r "$ROOT/helper/requirements.txt"
"$RUNTIME/bin/python" -c 'import pyatv' && echo "Runtime ready: $RUNTIME"
