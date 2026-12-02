#!/bin/bash
# Builds dist/bosectl.app: an Apple silicon (arm64), ad-hoc signed bundle,
# including the App Intents metadata that makes its Spotlight / Siri /
# Shortcuts actions discoverable.
set -euo pipefail
cd "$(dirname "$0")"

APP="dist/bosectl.app"
BIN="$APP/Contents/MacOS/bosectl"
TRIPLE="arm64-apple-macos26.0"
BUILD=(-c release --arch arm64)

echo "Compiling (arm64)..."
# Const values are what the App Intents metadata processor reads.
swift build "${BUILD[@]}" --product bosectl -Xswiftc -emit-const-values
PRODUCT="$(swift build "${BUILD[@]}" --show-bin-path)/bosectl"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$PRODUCT" "$BIN"

cp Resources/Info.plist "$APP/Contents/Info.plist"
for resource in AppIcon.icns; do
  if [ -f "Resources/$resource" ]; then
    cp "Resources/$resource" "$APP/Contents/Resources/$resource"
  fi
done
# The Hammerspoon helper the gear menu installs.
cp extras/hammerspoon/bosectl.lua "$APP/Contents/Resources/bosectl.lua"

echo "Extracting App Intents metadata..."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
find "$PWD/Sources/bosectl" -name '*.swift' | sort > "$WORK/sources.list"
# Release builds compile each module whole, producing one const-values file.
find "$PWD/.build" -path '*/bosectl.build/Release/*' -name 'bosectl-primary.swiftconstvalues' \
  > "$WORK/constvalues.list"
if [ ! -s "$WORK/constvalues.list" ]; then
  echo "error: no .swiftconstvalues produced for the bosectl module" >&2
  exit 1
fi
TOOLCHAIN="$(cd "$(dirname "$(xcrun --find swiftc)")/../.." && pwd)"
xcrun appintentsmetadataprocessor \
  --output "$APP/Contents/Resources" \
  --toolchain-dir "$TOOLCHAIN" \
  --module-name bosectl \
  --sdk-root "$(xcrun --show-sdk-path)" \
  --xcode-version "$(xcodebuild -version | awk '/Build version/ {print $3}')" \
  --platform-family macOS \
  --deployment-target 26.0 \
  --target-triple "$TRIPLE" \
  --source-file-list "$WORK/sources.list" \
  --swift-const-vals-list "$WORK/constvalues.list" \
  --force --quiet-warnings
test -f "$APP/Contents/Resources/Metadata.appintents/extract.actionsdata"

# Drop local symbols (about 2 MB); crash reports still symbolicate exported ones.
strip -x "$BIN"

# A stable designated requirement keeps the Bluetooth TCC grant across
# rebuilds instead of tying it to the ad-hoc cdhash.
codesign --force --sign - --identifier io.github.krishbinpaudel.bosectl \
  --requirements '=designated => identifier "io.github.krishbinpaudel.bosectl"' \
  "$APP"

echo "Built $APP"
lipo -info "$BIN"
echo "Designated requirement:"
codesign -d -r- "$APP" 2>&1 | sed -n '1,4p'
