#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/Scripts/build.sh"

APP_SRC="$ROOT/dist/SpaceSwitch.app"
APP_DST="$HOME/Applications/SpaceSwitch.app"
LAUNCH_AGENTS="$HOME/Library/LaunchAgents"
PLIST="$LAUNCH_AGENTS/local.litharts.SpaceSwitch.plist"

mkdir -p "$HOME/Applications"
rm -rf "$APP_DST"
cp -R "$APP_SRC" "$APP_DST"

# Stop previous instance if loaded
launchctl bootout "gui/$(id -u)/local.litharts.SpaceSwitch" 2>/dev/null || true
killall SpaceSwitch 2>/dev/null || true

mkdir -p "$LAUNCH_AGENTS"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>local.litharts.SpaceSwitch</string>
	<key>ProgramArguments</key>
	<array>
		<string>${APP_DST}/Contents/MacOS/SpaceSwitch</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<false/>
	<key>ProcessType</key>
	<string>Interactive</string>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
</dict>
</plist>
EOF

launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null \
  || launchctl enable "gui/$(id -u)/local.litharts.SpaceSwitch" 2>/dev/null \
  || true
launchctl kickstart -k "gui/$(id -u)/local.litharts.SpaceSwitch" 2>/dev/null \
  || open "$APP_DST"

cat <<MSG

SpaceSwitch installed:
  App: $APP_DST
  Login: $PLIST

Grant Accessibility (required to select individual windows):
  System Settings → Privacy & Security → Accessibility → enable SpaceSwitch

Option+Tab cycles windows on the current Space. Command+Tab opens the macOS app switcher.

MSG
