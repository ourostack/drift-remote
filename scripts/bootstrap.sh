#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

# The oldest XcodeGen that generates this project (project.yml's minimumXcodeGenVersion). Newer ones are fine: CI
# installs whatever Homebrew has.
minimum_version="2.46.0"
actual_version="$(xcodegen --version)"
actual_version="${actual_version#Version: }"
if [[ "$(printf '%s\n%s\n' "$minimum_version" "$actual_version" | sort -V | head -1)" != "$minimum_version" ]]; then
  print -u2 "Expected XcodeGen $minimum_version or newer; found $actual_version"
  exit 1
fi

xcodegen generate --spec project.yml
