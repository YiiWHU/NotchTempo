#!/bin/bash
# Run isolated fixtures. The optional UI tests also need a built app and a GUI session.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--ui" ) ]]; then
  echo "Usage: $0 [--ui]" >&2
  exit 2
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/notchtempo-tests.XXXXXX")"
trap 'rm -rf "$work"' EXIT
flags=(-fobjc-arc -Wall -Wextra -Werror -framework AppKit)
xcrun clang "${flags[@]}" -framework CoreAudio native-app/tests/volume.m -o "$work/volume"
"$work/volume"
xcrun clang "${flags[@]}" -framework CoreBluetooth -framework IOBluetooth \
  native-app/tests/headphones.m -o "$work/headphones"
"$work/headphones"
xcrun clang "${flags[@]}" -framework ApplicationServices -framework ImageIO -lsqlite3 \
  native-app/tests/metadata.m native-app/players.m -o "$work/metadata"
"$work/metadata"

if [[ ${1:-} != --ui ]]; then exit 0; fi
if [[ ! -f "NotchTempo.app/Contents/Resources/panel.js" ]]; then
  echo "Run bash native-app/build.sh before the UI tests." >&2
  exit 1
fi
unset PULSE_TEST_SHOW_SETTINGS
for test in autohide music; do
  app="$work/$test.app"
  ditto "NotchTempo.app" "$app"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier local.notchtempo.notch.check.$test" "$app/Contents/Info.plist"
  # music.m imports the player implementation to substitute test doubles.
  sources=(native-app/headphones.m native-app/metadata.m "native-app/tests/$test.m")
  if [[ $test == autohide ]]; then sources+=(native-app/players.m); fi
  xcrun clang "${flags[@]}" -I native-app -framework WebKit -framework QuartzCore -framework CoreAudio \
    -framework ApplicationServices -framework ImageIO -framework IOBluetooth -framework CoreBluetooth \
    -lsqlite3 "${sources[@]}" -o "$app/Contents/MacOS/NotchTempo"
  codesign --force --sign - "$app"
  "$app/Contents/MacOS/NotchTempo"
done
"$work/music.app/Contents/MacOS/NotchTempo" --check-restart
