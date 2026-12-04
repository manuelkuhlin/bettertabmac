#!/bin/bash
# Builds build/BetterTabMac.app and build/BetterTabMac.dmg (only the Command Line Tools are needed, no Xcode).
# Install: open the DMG and drag BetterTabMac onto the Applications folder.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/BetterTabMac.app"
DMG="build/BetterTabMac.dmg"
rm -rf "$APP" "$DMG" build/dmg
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Universal binary: runs on Apple silicon and Intel Macs.
SLICES=()
for arch in arm64 x86_64; do
    swiftc -O -swift-version 5 -target "$arch-apple-macos14" Sources/*.swift -o "build/slice-$arch"
    SLICES+=("build/slice-$arch")
done
lipo -create "${SLICES[@]}" -output "$APP/Contents/MacOS/BetterTabMac"
rm "${SLICES[@]}"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
echo "✓ App:  $APP"

# DMG with a link to the Applications folder (drag target)
mkdir -p build/dmg
cp -R "$APP" build/dmg/
ln -s /Applications "build/dmg/Applications"
if diskutil image create from --help >/dev/null 2>&1; then
    diskutil image create from --format UDZO --volumeName "BetterTabMac" build/dmg "$DMG" >/dev/null 2>&1
else
    hdiutil create -volname "BetterTabMac" -srcfolder build/dmg -ov -format UDZO "$DMG" >/dev/null  # macOS < 27
fi
rm -rf build/dmg
echo "✓ DMG:  $DMG"
