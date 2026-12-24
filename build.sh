#!/bin/bash
# Builds "Milki Notch Island.app" next to this script. Needs only Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
APP="Milki Notch Island.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Milki Notch Island</string>
<key>CFBundleDisplayName</key><string>Milki Notch Island</string>
<key>CFBundleIdentifier</key><string>io.github.milki1991.notch-island</string>
<key>CFBundleExecutable</key><string>NotchIsland</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.2.1</string>
<key>CFBundleVersion</key><string>4</string>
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
clang -O2 -fobjc-arc -dynamiclib -mmacosx-version-min=14.0 -framework Foundation $(printf -- '-arch %s ' ${ARCHS:-$(uname -m)}) Helper/cover.m -o "$APP/Contents/Frameworks/cover.dylib"
codesign --force --sign - "$APP/Contents/Frameworks/cover.dylib"
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"
