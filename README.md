# Couchpad

A menu bar remote for Apple TV on macOS 13+. Not affiliated with Apple Inc.

- Remote tab: clickpad (click or swipe), skip back/forward (10–60 s, set in Settings), Back, Home,
  Control Center, app switcher, playback and volume pills, wake/sleep/screensaver/TV settings
- Menu tab: every command by group with its shortcut; click to send
- Apps tab: searchable grid; click to open. Icons come from Apple's App Store lookup (only bundle
  IDs are sent; cached in ~/Library/Caches; turn off under Settings → App Icons)
- Speaker card: where the sound goes; open it to switch AirPlay speakers, pin them, star a favorite
- Type on the TV from the Mac keyboard
- Settings (in the popover): connect/disconnect, Wake-on-LAN, scan for other Apple TVs, remove the
  device, open at login, hide automatically, notifications, skip interval, trackpad speed,
  global shortcuts on/off, macros
- Macros: ordered steps (buttons, app launches, text, waits); "run only when" conditions
  ("current app is / is not …", all must hold)
- 24 global shortcuts, edited in the Keyboard Shortcuts window
- Trackpad mode (⌥T): moving selects, click is Select, two-finger swipe right/left is Back/Home,
  up/down is volume, Esc exits
- Reconnects after network drops and Mac sleep (unless you chose Disconnect)
- Pairing keys are stored in the Keychain; apart from the icon lookup, everything stays on your
  local network

## How it works

A SwiftUI/AppKit menu bar app (`Sources/Couchpad`) talks JSON lines to a small Python
helper (`helper/`) that uses [pyatv](https://pyatv.dev) for the Companion and AirPlay
protocols. Logic with no UI (shortcuts, macros, the wire format, trackpad gestures,
settings) lives in `Sources/CouchpadCore` and is unit tested.

## Build and run

```bash
./scripts/setup-runtime.sh   # Python venv with pyatv in ~/Library/Application Support/Couchpad/runtime
./scripts/build-app.sh       # builds build/Couchpad.app
open build/Couchpad.app
```

Pairing asks for two codes from the TV: first AirPlay (speaker switching and volume), then
Companion (remote control). AirPlay can be skipped.

## Tests

```bash
./scripts/test.sh
```

Notes:
- Builds go through a symlink without spaces because SwiftPM's macro plugins fail on paths with spaces.
- With only the Command Line Tools installed, builds use the macOS 26.5 SDK: the macOS 27 SDK's
  SwiftUI needs a macro plugin that ships only with Xcode.
- `srptools` is pinned to 1.0.1; version 2.0 breaks pyatv 0.18 pairing.
