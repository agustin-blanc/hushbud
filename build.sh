#!/bin/bash
# Compila AirMeet y lo empaqueta en build/AirMeet.app (firma ad hoc).
set -euo pipefail
cd "$(dirname "$0")"

VER=$(sw_vers -productVersion)
if [[ ${VER%%.*} -lt 14 ]]; then
  echo "Necesitás macOS 14 o posterior (tenés $VER)."; exit 1
fi
if ! xcode-select -p >/dev/null 2>&1 || ! command -v swiftc >/dev/null; then
  echo "Faltan las Command Line Tools. Instalalas con:  xcode-select --install"; exit 1
fi
echo "macOS $VER · $(swiftc --version 2>&1 | head -1)"

APP=build/AirMeet.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -O -swift-version 5 Sources/main.swift -o "$APP/Contents/MacOS/AirMeet"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --identifier com.local.airmeet "$APP"

echo "OK → $APP"
