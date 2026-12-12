#!/bin/bash
# Builds Hushbud into build/Hushbud.app (ad hoc signed).
set -euo pipefail
cd "$(dirname "$0")"

VERSION=$(sw_vers -productVersion)
if [[ ${VERSION%%.*} -lt 14 ]]; then
  echo "Hushbud needs macOS 14 or later (found $VERSION)."; exit 1
fi
if ! xcode-select -p >/dev/null 2>&1 || ! command -v swiftc >/dev/null; then
  echo "Command Line Tools are missing. Install them with:  xcode-select --install"; exit 1
fi
echo "macOS $VERSION · $(swiftc --version 2>&1 | head -1)"

APP=build/Hushbud.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -O -swift-version 5 Sources/*.swift -o "$APP/Contents/MacOS/Hushbud"
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Assets/MenuBar*.png "$APP/Contents/Resources/"
codesign --force --sign - --identifier io.github.agustin-blanc.hushbud "$APP"

# Chrome extension, zipped for the Chrome Web Store. The store rejects the "key"
# field (it assigns its own), so it is removed from the packaged manifest.
rm -rf build/extension-store build/hushbud-extension.zip
cp -R extension build/extension-store
grep -v '"key":' extension/manifest.json > build/extension-store/manifest.json
(cd build/extension-store && zip -qr ../hushbud-extension.zip . -x '.*')

echo "Built $APP and build/hushbud-extension.zip"
