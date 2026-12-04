#!/bin/bash
# Builds ResearchTimer, installs it into /Applications and launches it.
# Usage: ./build.sh (run from this folder)
#        RT_NO_INSTALL=1 ./build.sh   -> only builds dist/ResearchTimer.app (used for releases)
set -e
cd "$(dirname "$0")"

VERSION="$(cat VERSION 2>/dev/null || echo 1.0.0)"
DEST="/Applications"
if [ ! -w "$DEST" ]; then
  DEST="$HOME/Applications"
  mkdir -p "$DEST"
fi
WORK="$(mktemp -d)"
APP="$WORK/ResearchTimer.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "⏱  Compiling ResearchTimer $VERSION..."
if [ -n "$RT_NO_INSTALL" ]; then
  # Release: universal binary for Apple silicon and Intel
  swiftc -O -parse-as-library -target arm64-apple-macos13.0 -o "$WORK/rt-arm64" Sources/*.swift
  swiftc -O -parse-as-library -target x86_64-apple-macos13.0 -o "$WORK/rt-x86_64" Sources/*.swift
  lipo -create "$WORK/rt-arm64" "$WORK/rt-x86_64" -output "$APP/Contents/MacOS/ResearchTimer"
else
  swiftc -O -parse-as-library -o "$APP/Contents/MacOS/ResearchTimer" Sources/*.swift
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>ResearchTimer</string>
  <key>CFBundleIdentifier</key><string>com.junwon.researchtimer</string>
  <key>CFBundleName</key><string>ResearchTimer</string>
  <key>CFBundleDisplayName</key><string>ResearchTimer</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>브라우저에서 지금 보고 있는 사이트가 연구 사이트인지 확인하려고 주소를 읽습니다. 주소는 도메인만 저장하고 밖으로 보내지 않습니다.</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

if [ -n "$RT_NO_INSTALL" ]; then
  rm -rf dist && mkdir -p dist
  cp -R "$APP" dist/ResearchTimer.app
  rm -rf "$WORK"
  echo "✅ Built: dist/ResearchTimer.app (version $VERSION)"
  exit 0
fi

# Quit the running copy (it saves its log on quit) and replace it
osascript -e 'quit app id "com.junwon.researchtimer"' >/dev/null 2>&1 || true
sleep 1
pkill -x ResearchTimer 2>/dev/null || true
rm -rf "$DEST/ResearchTimer.app"
cp -R "$APP" "$DEST/ResearchTimer.app"
rm -rf "$WORK"

echo "✅ Installed: $DEST/ResearchTimer.app"
open "$DEST/ResearchTimer.app"
