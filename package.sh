#!/bin/bash
# Makes "Milki Notch Island.dmg", which runs on both Apple silicon and Intel Macs.
set -euo pipefail
cd "$(dirname "$0")"
ARCHS="arm64 x86_64" ./build.sh
DIR=$(mktemp -d)
trap 'rm -rf "$DIR"' EXIT
ditto "Milki Notch Island.app" "$DIR/Milki Notch Island.app"
ln -s /Applications "$DIR/Applications"
hdiutil create -quiet -ov -volname "Milki Notch Island" -srcfolder "$DIR" -format UDZO "Milki Notch Island.dmg"
echo "Built $PWD/Milki Notch Island.dmg"
