#!/bin/bash
# Makes "Notch Island.dmg", which runs on both Apple silicon and Intel Macs.
set -euo pipefail
cd "$(dirname "$0")"
ARCHS="arm64 x86_64" ./build.sh
DIR=$(mktemp -d)
trap 'rm -rf "$DIR"' EXIT
ditto "Notch Island.app" "$DIR/Notch Island.app"
ln -s /Applications "$DIR/Applications"
hdiutil create -quiet -ov -volname "Notch Island" -srcfolder "$DIR" -format UDZO "Notch Island.dmg"
echo "Built $PWD/Notch Island.dmg"
