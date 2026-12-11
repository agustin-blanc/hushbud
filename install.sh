#!/bin/bash
# Builds Hushbud, copies it to ~/Applications and launches it. No sudo needed.
set -euo pipefail
cd "$(dirname "$0")"

bash build.sh

DEST="$HOME/Applications/Hushbud.app"
mkdir -p "$HOME/Applications"
pkill -x Hushbud 2>/dev/null && sleep 0.5 || true
rm -rf "$DEST"
cp -R build/Hushbud.app "$DEST"
open "$DEST"

echo "Installed to $DEST"
echo "Live log:  tail -f ~/Library/Logs/Hushbud.log"
