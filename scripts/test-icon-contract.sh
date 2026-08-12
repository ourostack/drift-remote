#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
icon_dir="$repo_root/DriftRemote/Resources/Assets.xcassets/AppIcon.appiconset"

for filename in AppIcon-1024.png AppIcon-1024-dark.png AppIcon-1024-tinted.png; do
  file="$icon_dir/$filename"
  [[ -f "$file" ]]
  [[ "$(sips -g pixelWidth "$file" | awk '/pixelWidth/{print $2}')" == "1024" ]]
  [[ "$(sips -g pixelHeight "$file" | awk '/pixelHeight/{print $2}')" == "1024" ]]
  [[ "$(sips -g hasAlpha "$file" | awk '/hasAlpha/{print $2}')" == "no" ]]
done

grep -q 'AppIcon-1024.png' "$icon_dir/Contents.json"
