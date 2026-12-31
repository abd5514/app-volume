#!/bin/bash
# Builds "build/App Volume.app". Signed locally only, so macOS may ask for permission again after a rebuild.
set -euo pipefail
cd "$(dirname "$0")"
APP="build/App Volume.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx14.4" Sources/*.swift -o "$APP/Contents/MacOS/AppVolume"
swift make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cp Info.plist "$APP/Contents/Info.plist"
xattr -cr "$APP"
codesign --force --sign - "$APP"
echo "Built $APP"
