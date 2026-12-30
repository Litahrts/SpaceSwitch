#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/spaceswitch-tests.XXXXXX")"
trap 'rm -rf -- "$TEST_DIR"' EXIT

swiftc -warnings-as-errors \
  -o "$TEST_DIR/SpaceSwitchTests" \
  "$ROOT/Sources/WindowHistory.swift" \
  "$ROOT/Sources/WindowList.swift" \
  "$ROOT/Sources/WindowSelection.swift" \
  "$ROOT"/Tests/*.swift
"$TEST_DIR/SpaceSwitchTests"
