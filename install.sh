#!/bin/bash
# Installs the latest ResearchTimer release into /Applications and launches it. No build needed.
# Usage: curl -fsSL https://raw.githubusercontent.com/junwon0901/ResearchTimer/main/install.sh | bash
#
# macOS remembers permissions (Screen Recording, Automation) by the app's signature. Release
# builds carry a throwaway signature, so the installer re-signs the app with a certificate made
# once on this Mac. Every update then has the same signature and keeps its permissions.
set -e

REPO_URL="https://github.com/junwon0901/ResearchTimer/releases/latest/download/ResearchTimer.zip"
IDENTITY="ResearchTimer Local Signing"
KEYCHAIN="${RT_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"

# Creates the signing certificate in the keychain the first time
ensure_identity() {
  if security find-certificate -c "$IDENTITY" "$KEYCHAIN" >/dev/null 2>&1; then
    return 0
  fi
  local t
  t="$(mktemp -d)"
  cat > "$t/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $IDENTITY
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
  # macOS's own openssl (LibreSSL) writes a .p12 that `security import` accepts
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$t/cert.cnf" \
    -keyout "$t/key.pem" -out "$t/cert.pem" >/dev/null 2>&1
  /usr/bin/openssl pkcs12 -export -inkey "$t/key.pem" -in "$t/cert.pem" -name "$IDENTITY" \
    -out "$t/id.p12" -passout pass:researchtimer >/dev/null 2>&1
  security import "$t/id.p12" -k "$KEYCHAIN" -P researchtimer -T /usr/bin/codesign >/dev/null
  rm -rf "$t"
}

# Re-signs the app; falls back to the release signature if anything goes wrong
sign_app() {
  if ensure_identity && codesign --force --sign "$IDENTITY" --keychain "$KEYCHAIN" "$1" >/dev/null 2>&1; then
    echo "🔏 Signed with \"$IDENTITY\" (permissions are kept across updates)"
  else
    echo "⚠️  Could not sign with a local certificate; macOS may ask for permissions again after updates"
  fi
}

main() {
  local dest="/Applications"
  if [ ! -w "$dest" ]; then
    dest="$HOME/Applications"
    mkdir -p "$dest"
  fi
  local work
  work="$(mktemp -d)"

  echo "⏱  Downloading ResearchTimer..."
  curl -fsSL "$REPO_URL" -o "$work/ResearchTimer.zip"
  ditto -x -k "$work/ResearchTimer.zip" "$work"

  # Quit a running copy gracefully so today's log is saved
  osascript -e 'quit app id "com.junwon.researchtimer"' >/dev/null 2>&1 || true
  sleep 1

  rm -rf "$dest/ResearchTimer.app"
  cp -R "$work/ResearchTimer.app" "$dest/ResearchTimer.app"
  # The app is not notarized; make sure macOS does not block it
  xattr -dr com.apple.quarantine "$dest/ResearchTimer.app" 2>/dev/null || true
  sign_app "$dest/ResearchTimer.app"
  rm -rf "$work"

  echo "✅ Installed: $dest/ResearchTimer.app"
  open "$dest/ResearchTimer.app"
}

# RT_SOURCE_ONLY=1 loads the functions without installing (used by the CI signing test)
if [ -z "$RT_SOURCE_ONLY" ]; then
  main
fi
