#!/bin/zsh
# Draws the app icon's three looks (light, dark, tinted) from design/icon*.svg into the asset catalog, 1024 pixels
# square with no transparency, as the App Store asks.
set -euo pipefail
cd "$(dirname "$0")/.."
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
icons="DriftRemote/Resources/Assets.xcassets/AppIcon.appiconset"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
for look in "" -dark -tinted; do
  { print '<!doctype html><style>*{margin:0}svg{display:block;width:1024px;height:1024px}</style>'; cat "design/icon$look.svg"; } > "$work/icon.html"
  "$chrome" --headless=new --mute-audio --hide-scrollbars --force-color-profile=srgb --window-size=1024,1024 \
    --screenshot="$work/icon.png" "file://$work/icon.html" >/dev/null 2>&1
  python3 -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).convert("RGB").save(sys.argv[2], optimize=True)' \
    "$work/icon.png" "$icons/AppIcon-1024$look.png"
done
