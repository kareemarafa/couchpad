#!/bin/bash
# Builds build/Couchpad.app (release, ad-hoc signed).
# Uses the macOS 26.5 SDK when present: the macOS 27 SDK's SwiftUI needs a
# macro plugin that ships only with full Xcode, not the Command Line Tools.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${TMPDIR:-/tmp}/couchpad-work"
APP="$ROOT/build/Couchpad.app"

mkdir -p "$WORK"
ln -sfn "$ROOT" "$WORK/src"   # SwiftPM macro plugins break on paths with spaces
SDK_26="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
if [ -z "${SDKROOT:-}" ] && [ -d "$SDK_26" ]; then export SDKROOT="$SDK_26"; fi

(cd "$WORK/src" && swift build -c release --scratch-path "$WORK/release")
BIN="$(cd "$WORK/src" && swift build -c release --scratch-path "$WORK/release" --show-bin-path)/Couchpad"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/helper"
cp "$BIN" "$APP/Contents/MacOS/Couchpad"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/helper/couchpad_helper.py" "$ROOT/helper/tv_session.py" "$ROOT/helper/requirements.txt" \
   "$APP/Contents/Resources/helper/"
# COUCHPAD_SIGN_IDENTITY: a code-signing identity (name or SHA-1). Open at Login needs a
# real certificate; without one the app is signed ad hoc and that switch won't work.
codesign --force --sign "${COUCHPAD_SIGN_IDENTITY:--}" --timestamp=none "$APP"
echo "Built $APP"
