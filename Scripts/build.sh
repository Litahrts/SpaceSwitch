#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/dist/SpaceSwitch.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RES_DIR="$APP_DIR/Contents"

rm -rf "$ROOT/dist"
mkdir -p "$MACOS_DIR"

ARCH="$(uname -m)"
case "$ARCH" in
  arm64) TARGET="arm64-apple-macosx13.0" ;;
  *)     TARGET="x86_64-apple-macosx13.0" ;;
esac

swiftc -O \
  -target "$TARGET" \
  -framework Cocoa \
  -framework Carbon \
  -framework ApplicationServices \
  -o "$MACOS_DIR/SpaceSwitch" \
  "$ROOT"/Sources/*.swift

cp "$ROOT/Info.plist" "$RES_DIR/Info.plist"
# PkgInfo
printf 'APPL????' > "$RES_DIR/PkgInfo"

codesign --force --sign - --timestamp=none "$APP_DIR"
codesign --verify --strict "$APP_DIR"

echo "Built $APP_DIR"
