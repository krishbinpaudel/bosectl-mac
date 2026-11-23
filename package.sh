#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"

./build.sh

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
RELEASE="$ROOT/dist/release"
rm -rf "$RELEASE"
mkdir -p "$RELEASE"

APP="$ROOT/dist/bosectl.app"

echo "Creating zip..."
ditto -c -k --keepParent "$APP" "$RELEASE/bosectl-mac-$VERSION.zip"

echo "Creating dmg..."
DMG_DIR="$ROOT/dist/dmg"
rm -rf "$DMG_DIR"
mkdir -p "$DMG_DIR"
cp -R "$APP" "$DMG_DIR/"
ln -s /Applications "$DMG_DIR/Applications"
cat > "$DMG_DIR/READ ME - macOS blocked the app.txt" <<'TXT'
bosectl is not notarized. macOS Gatekeeper blocks the first launch.
This is expected. Do not click "Move to Trash".

1. Open Applications in Finder.
2. Right-click bosectl, choose Open, then Open.
3. If that does not work: double-click bosectl, click Done, then
   System Settings > Privacy & Security > Open Anyway.

Terminal alternative:
  xattr -dr com.apple.quarantine /Applications/bosectl.app
  open /Applications/bosectl.app

Then allow Bluetooth and follow the setup guide.
Full steps: INSTALL.md in the repository.
TXT
hdiutil create -volname "bosectl $VERSION" -srcfolder "$DMG_DIR" \
  -ov -format UDZO "$RELEASE/bosectl-mac-$VERSION.dmg" >/dev/null
rm -rf "$DMG_DIR"

echo "Creating source archive..."
STAGE=$(mktemp -d)
mkdir -p "$STAGE/bosectl-mac"
rsync -a \
  --exclude 'dist/' \
  --exclude '.build/' \
  --exclude '.superpowers/' \
  --exclude '.git/' --exclude 'rejig/' \
  --exclude '.DS_Store' \
  --exclude '*.zip' \
  --exclude '*.dmg' \
  "$ROOT/" "$STAGE/bosectl-mac/"
(cd "$STAGE" && zip -qr "$RELEASE/bosectl-mac-$VERSION-source.zip" bosectl-mac)
rm -rf "$STAGE"

echo "Checksums..."
(cd "$RELEASE" && shasum -a 256 * > SHA256SUMS.txt)

echo
ls -lh "$RELEASE"
echo
echo "Release artifacts in: $RELEASE"
