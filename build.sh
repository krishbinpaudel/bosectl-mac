#!/bin/bash
# Builds dist/BoseBuddy.app: a universal (arm64 + x86_64), ad-hoc signed bundle.
set -euo pipefail
cd "$(dirname "$0")"

APP="dist/BoseBuddy.app"
BIN="$APP/Contents/MacOS/BoseBuddy"
ARCHS=(--arch arm64 --arch x86_64)

echo "Compiling (arm64 + x86_64)..."
swift build -c release "${ARCHS[@]}" --product BoseBuddy
PRODUCT="$(swift build -c release "${ARCHS[@]}" --show-bin-path)/BoseBuddy"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$PRODUCT" "$BIN"

cp Resources/Info.plist "$APP/Contents/Info.plist"
for resource in AppIcon.icns MenuIcon.png MenuIcon@2x.png MenuIcon@3x.png; do
  if [ -f "Resources/$resource" ]; then
    cp "Resources/$resource" "$APP/Contents/Resources/$resource"
  fi
done

# A stable designated requirement keeps the Bluetooth TCC grant across
# rebuilds instead of tying it to the ad-hoc cdhash.
codesign --force --sign - --identifier com.bosebuddy.app \
  --requirements '=designated => identifier "com.bosebuddy.app"' \
  "$APP"

echo "Built $APP"
lipo -info "$BIN"
echo "Designated requirement:"
codesign -d -r- "$APP" 2>&1 | sed -n '1,4p'
