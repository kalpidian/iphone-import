#!/bin/sh
# Builds build/iPhone-Import-<version>.dmg: the app and an Applications shortcut, for drag-to-install.
set -eu
cd "$(dirname "$0")/.."
./scripts/bundle-app.sh
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
STAGE="build/dmg-staging"
DMG="build/iPhone-Import-$VERSION.dmg"
rm -rf "$STAGE"
mkdir -p "$STAGE"
ditto "build/iPhone Import.app" "$STAGE/iPhone Import.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "iPhone Import" -srcfolder "$STAGE" -format UDZO -ov "$DMG"
rm -rf "$STAGE"
echo "Built $DMG"
