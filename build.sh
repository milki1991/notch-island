#!/bin/bash
# Builds "Notch Island.app" next to this script. Needs only Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
APP="Notch Island.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Notch Island</string>
<key>CFBundleIdentifier</key><string>local.notch-island</string>
<key>CFBundleExecutable</key><string>NotchIsland</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Lets the music buttons in the notch control Spotify and Music.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Shows your next events in the notch.</string>
</dict></plist>
P
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
for A in ${ARCHS:-$(uname -m)}; do
  swiftc -O -swift-version 5 -target "$A-apple-macos14.0" Sources/*.swift -o "$TMP/$A"
done
lipo -create "$TMP"/* -output "$APP/Contents/MacOS/NotchIsland"
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"
