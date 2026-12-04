#!/bin/bash
# Installs the latest ResearchTimer release into /Applications and launches it. No build needed.
# Usage: curl -fsSL https://raw.githubusercontent.com/junwon0901/ResearchTimer/main/install.sh | bash
set -e

URL="https://github.com/junwon0901/ResearchTimer/releases/latest/download/ResearchTimer.zip"
DEST="/Applications"
if [ ! -w "$DEST" ]; then
  DEST="$HOME/Applications"
  mkdir -p "$DEST"
fi
WORK="$(mktemp -d)"

echo "⏱  Downloading ResearchTimer..."
curl -fsSL "$URL" -o "$WORK/ResearchTimer.zip"
ditto -x -k "$WORK/ResearchTimer.zip" "$WORK"

# Quit a running copy gracefully so today's log is saved
osascript -e 'quit app id "com.junwon.researchtimer"' >/dev/null 2>&1 || true
sleep 1

rm -rf "$DEST/ResearchTimer.app"
cp -R "$WORK/ResearchTimer.app" "$DEST/ResearchTimer.app"
# The app is not notarized; make sure macOS does not block it
xattr -dr com.apple.quarantine "$DEST/ResearchTimer.app" 2>/dev/null || true
rm -rf "$WORK"

echo "✅ Installed: $DEST/ResearchTimer.app"
open "$DEST/ResearchTimer.app"
