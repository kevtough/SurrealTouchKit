#!/bin/bash
# Builds SurrealPointer.app (menu-bar app) into ./build.
# Signing: set SIGN_IDENTITY to a codesigning identity so macOS keeps the Accessibility grant
# across rebuilds; otherwise it is ad-hoc signed and you re-grant Accessibility after each build.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product SurrealPointer
APP=build/SurrealPointer.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/SurrealPointer "$APP/Contents/MacOS/SurrealPointer"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.surrealtouchkit.SurrealPointer</string>
  <key>CFBundleName</key><string>SurrealPointer</string>
  <key>CFBundleExecutable</key><string>SurrealPointer</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSBluetoothAlwaysUsageDescription</key><string>SurrealPointer connects to Surreal Touch controllers over Bluetooth.</string>
</dict></plist>
PLIST
codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"
echo "Built $APP"
