#!/bin/bash
# Builds AirMeet into build/AirMeet.app (ad hoc signed).
set -euo pipefail
cd "$(dirname "$0")"

VERSION=$(sw_vers -productVersion)
if [[ ${VERSION%%.*} -lt 14 ]]; then
  echo "AirMeet needs macOS 14 or later (found $VERSION)."; exit 1
fi
if ! xcode-select -p >/dev/null 2>&1 || ! command -v swiftc >/dev/null; then
  echo "Command Line Tools are missing. Install them with:  xcode-select --install"; exit 1
fi
echo "macOS $VERSION · $(swiftc --version 2>&1 | head -1)"

APP=build/AirMeet.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -O -swift-version 5 Sources/main.swift -o "$APP/Contents/MacOS/AirMeet"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --identifier com.local.airmeet "$APP"

echo "Built $APP"
