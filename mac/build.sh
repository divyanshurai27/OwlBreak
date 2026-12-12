#!/bin/bash
# Builds OwlBreak.app (Intel + Apple Silicon) with the Swift compiler from Xcode / Command Line Tools.
# Usage: mac/build.sh   ->  mac/build/OwlBreak.app and mac/build/OwlBreak-mac.zip
set -euo pipefail
cd "$(dirname "$0")"

OUT=build
APP="$OUT/OwlBreak.app"
rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos11" -framework Cocoa -framework CoreAudio Sources/*.swift -o "$OUT/OwlBreak-$arch"
done
lipo -create "$OUT/OwlBreak-arm64" "$OUT/OwlBreak-x86_64" -output "$APP/Contents/MacOS/OwlBreak"
rm "$OUT/OwlBreak-arm64" "$OUT/OwlBreak-x86_64"
cp Info.plist "$APP/Contents/Info.plist"

# Ad-hoc signature: required for Apple Silicon to run it at all (this is not Apple notarization).
codesign --force --deep --sign - "$APP"

(cd "$OUT" && ditto -c -k --keepParent OwlBreak.app OwlBreak-mac.zip)
echo "Built $APP"
