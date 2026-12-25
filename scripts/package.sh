#!/bin/bash
# Produce the source archive first, then build both releases from that exact tree.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' native-app/Info.plist)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid version" >&2; exit 1; }
name="NotchTempo-$version"
work="$(mktemp -d "${TMPDIR:-/tmp}/notchtempo-release.XXXXXX")"
trap 'rm -rf "$work"' EXIT
export COPYFILE_DISABLE=1
src="$work/$name"
source_zip="$name-source.zip"
app_zip="$name-macOS-universal.zip"
widget_zip="$name-Uebersicht.zip"
mkdir -p "$src"/{docs/images,scripts,native-app/tests,notchtempo.widget/lib}

# Only ship reviewed files. In particular, do not recurse through a working checkout.
files=(
  .gitignore LICENSE README.md README.en.md docs/images/{light.png,dark.png,icon.png,demo.gif}
  scripts/package.sh scripts/test.sh
  notchtempo.widget/index.jsx notchtempo.widget/lib/{metrics.m,music.jxa}
  native-app/{Info.plist,NotchTempo.icns,build.sh,main.m,dom.js,panel.html,panel.js}
  native-app/{audio,headphones,metadata,players}.{m,h}
  native-app/tests/{autohide,headphones,metadata,music,volume}.m
)
for file in "${files[@]}"; do
  mode=644
  if [[ $file == *.sh ]]; then mode=755; fi
  /usr/bin/install -m "$mode" "$file" "$src/$file"
done
(
  cd "$work"
  /usr/bin/zip -q -X -r "$source_zip" "$name"
)
bash "$src/native-app/build.sh"
mv "$src/NotchTempo.zip" "$work/$app_zip"
(
  cd "$src"
  /usr/bin/install -m 755 "NotchTempo.app/Contents/MacOS/metrics" notchtempo.widget/lib/metrics
  /usr/bin/install -m 644 LICENSE notchtempo.widget/LICENSE
  /usr/bin/zip -q -X "$work/$widget_zip" notchtempo.widget/{LICENSE,index.jsx} notchtempo.widget/lib/{music.jxa,metrics}
)
cd "$work"
archives=("$source_zip" "$app_zip" "$widget_zip")
for archive in "${archives[@]}"; do /usr/bin/unzip -tq "$archive"; done
unzip -p "$source_zip" "$name/LICENSE" | cmp "$root/LICENSE" -
unzip -p "$app_zip" "NotchTempo.app/Contents/Resources/LICENSE" | cmp "$root/LICENSE" -
unzip -p "$widget_zip" "notchtempo.widget/LICENSE" | cmp "$root/LICENSE" -
/usr/bin/shasum -a 256 "${archives[@]}" > SHA256SUMS.txt
mkdir -p "$root/dist"
mv "${archives[@]}" SHA256SUMS.txt "$root/dist/"
cd "$root/dist"
/usr/bin/shasum -a 256 -c SHA256SUMS.txt
printf 'Release files in %s\n' "$PWD"
