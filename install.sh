#!/bin/bash
# Installs ResearchTimer into /Applications and launches it. No build needed.
# The repository is private, so the release zip comes from one of:
#   ./install.sh ~/Downloads/ResearchTimer.zip   (a zip downloaded from the Releases page)
#   ./install.sh                                 (latest release via the GitHub CLI, if `gh` is signed in)
set -e

REPO="junwon0901/ResearchTimer"
DEST="/Applications"
if [ ! -w "$DEST" ]; then
  DEST="$HOME/Applications"
  mkdir -p "$DEST"
fi
WORK="$(mktemp -d)"

if [ -n "$1" ]; then
  cp "$1" "$WORK/ResearchTimer.zip"
elif command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  echo "⏱  Downloading the latest ResearchTimer release..."
  gh release download --repo "$REPO" --pattern ResearchTimer.zip --dir "$WORK"
else
  echo "Download ResearchTimer.zip from https://github.com/$REPO/releases/latest"
  echo "then run: ./install.sh ~/Downloads/ResearchTimer.zip"
  exit 1
fi
ditto -x -k "$WORK/ResearchTimer.zip" "$WORK"

# Quit a running copy gracefully so today's log is saved
osascript -e 'quit app id "com.junwon.researchtimer"' >/dev/null 2>&1 || true
sleep 1

rm -rf "$DEST/ResearchTimer.app"
cp -R "$WORK/ResearchTimer.app" "$DEST/ResearchTimer.app"
# The app is not notarized; downloaded copies are quarantined and would be blocked
xattr -dr com.apple.quarantine "$DEST/ResearchTimer.app" 2>/dev/null || true
rm -rf "$WORK"

echo "✅ Installed: $DEST/ResearchTimer.app"
open "$DEST/ResearchTimer.app"
