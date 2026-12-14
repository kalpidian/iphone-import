#!/bin/sh
# Builds build/iPhone Import.app from the Swift package (release build).
set -eu
cd "$(dirname "$0")/.."
swift build -c release --arch arm64 --arch x86_64 --product IPhoneImport
APP="build/iPhone Import.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/IPhoneImport" "$APP/Contents/MacOS/iPhone Import"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
echo "Built $APP"
