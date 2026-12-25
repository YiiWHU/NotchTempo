#!/bin/bash
set -euo pipefail

src_dir="$(cd "$(dirname "$0")" && pwd)"
project_dir="$(dirname "$src_dir")"
widget_dir="$project_dir/notchtempo.widget"
build_dir="$(mktemp -d "${TMPDIR:-/tmp}/notchtempo-app.XXXXXX")"
trap 'rm -rf "$build_dir"' EXIT
app="$build_dir/NotchTempo.app"
contents="$app/Contents"
resources="$contents/Resources"
mkdir -p "$contents/MacOS" "$resources"
cp "$src_dir/Info.plist" "$contents/Info.plist"
cp "$project_dir/LICENSE" "$resources/LICENSE"
cp "$src_dir/NotchTempo.icns" "$resources/NotchTempo.icns"
cp "$src_dir/panel.html" "$resources/panel.html"
cp "$widget_dir/lib/music.jxa" "$resources/music.jxa"
{
  cat "$src_dir/dom.js"
  sed -e '/^import { React, run } from "uebersicht";$/d' -e 's/^export //' "$widget_dir/index.jsx"
  cat "$src_dir/panel.js"
} > "$resources/panel.js"

args=(-fobjc-arc -O2 -Wall -Wextra -Werror -arch arm64 -arch x86_64 -mmacosx-version-min=12.0)
xcrun clang "${args[@]}" -framework AppKit -framework QuartzCore -framework WebKit -framework CoreAudio \
  -framework ApplicationServices -framework ImageIO -framework IOBluetooth -framework CoreBluetooth -lsqlite3 \
  "$src_dir/main.m" "$src_dir/audio.m" "$src_dir/headphones.m" \
  "$src_dir/players.m" "$src_dir/metadata.m" -o "$contents/MacOS/NotchTempo"
xcrun clang "${args[@]}" -framework Foundation -framework IOKit -lIOReport "$widget_dir/lib/metrics.m" -o "$contents/MacOS/metrics"
codesign --force --sign - "$contents/MacOS/metrics"
codesign --force --sign - "$app"
codesign --verify --deep --strict --all-architectures "$app"
ditto -c -k --norsrc --keepParent "$app" "$build_dir/NotchTempo.zip"
ditto "$app" "$project_dir/NotchTempo.app"
mv "$build_dir/NotchTempo.zip" "$project_dir/NotchTempo.zip"
