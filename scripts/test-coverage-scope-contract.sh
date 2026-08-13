#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
coverage_script="$repo_root/scripts/check-added-line-coverage.rb"
base="2827a2182f065b2e6dda72ecf31f9911b5b19fbf"

scope_output="$({
  DRIFT_COVERAGE_BASE="$base" \
  DRIFT_COVERAGE_SCOPE=unit1 \
  DRIFT_COVERAGE_VALIDATE_SCOPE_ONLY=1 \
  "$coverage_script"
} 2>&1)"
[[ "$scope_output" == "PASS: coverage scope unit1 resolved 4 changed paths" ]]

set +e
missing_output="$({
  DRIFT_COVERAGE_BASE="$base" \
  DRIFT_COVERAGE_PATHS='DriftRemote/App/RemoteCoordinator.swift:DriftRemote/Model/PointerEngine.swift' \
  DRIFT_COVERAGE_VALIDATE_SCOPE_ONLY=1 \
  "$coverage_script"
} 2>&1)"
missing_exit=$?
set -e
[[ $missing_exit -ne 0 ]]
[[ "$missing_output" == *"Coverage paths absent from diff: DriftRemote/Model/PointerEngine.swift"* ]]

set +e
mixed_output="$({
  DRIFT_COVERAGE_BASE="$base" \
  DRIFT_COVERAGE_SCOPE=unit1 \
  DRIFT_COVERAGE_PATHS='DriftRemote/Model/PhysicalTestReport.swift' \
  DRIFT_COVERAGE_VALIDATE_SCOPE_ONLY=1 \
  "$coverage_script"
} 2>&1)"
mixed_exit=$?
set -e
[[ $mixed_exit -ne 0 ]]
[[ "$mixed_output" == *"DRIFT_COVERAGE_SCOPE and DRIFT_COVERAGE_PATHS are mutually exclusive"* ]]
