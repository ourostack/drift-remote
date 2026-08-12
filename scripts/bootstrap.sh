#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

required_version="2.46.0"
actual_version="$(xcodegen --version)"
if [[ "$actual_version" != "Version: $required_version" && "$actual_version" != "$required_version" ]]; then
  print -u2 "Expected XcodeGen $required_version; found $actual_version"
  exit 1
fi

xcodegen generate --spec project.yml
