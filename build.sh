#!/bin/bash
# Builds "Tab Discarder.app" and installs it to ~/Applications.
#
# A random token shared by the app and the Chrome extension is created on the
# first build and kept in ~/Library/Application Support/TabDiscarder/token, so
# rebuilding never breaks an extension you have already loaded in Chrome.
set -euo pipefail
cd "$(dirname "$0")"

SUPPORT="$HOME/Library/Application Support/TabDiscarder"
TOKEN_FILE="$SUPPORT/token"
mkdir -p "$SUPPORT"
if [ ! -s "$TOKEN_FILE" ]; then
  openssl rand -hex 16 > "$TOKEN_FILE"
  chmod 600 "$TOKEN_FILE"
fi
TOKEN="$(tr -d '[:space:]' < "$TOKEN_FILE")"

APP="build/Tab Discarder.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/src

# Inject the token into build copies only; the sources keep the placeholder.
sed "s/__TOKEN__/$TOKEN/" app/main.swift > build/src/main.swift
cp -R extension "$APP/Contents/Resources/ChromeExtension"
sed -i '' "s/__TOKEN__/$TOKEN/" "$APP/Contents/Resources/ChromeExtension/background.js"

echo "Compiling…"
swiftc -O -swift-version 5 -target arm64-apple-macos14 \
  -o "$APP/Contents/MacOS/TabDiscarder" build/src/main.swift

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Tab Discarder</string>
  <key>CFBundleDisplayName</key><string>Tab Discarder</string>
  <key>CFBundleIdentifier</key><string>local.tabdiscarder</string>
  <key>CFBundleExecutable</key><string>TabDiscarder</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

codesign --force --deep -s - "$APP"

mkdir -p "$HOME/Applications"
pkill -x TabDiscarder || true
rm -rf "$HOME/Applications/Tab Discarder.app"
cp -R "$APP" "$HOME/Applications/"
open "$HOME/Applications/Tab Discarder.app"
echo "Installed and launched: ~/Applications/Tab Discarder.app"
echo "First time? Click the menu bar icon → Set Up Chrome Extension…"
