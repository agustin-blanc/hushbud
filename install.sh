#!/bin/bash
# Compila, copia a ~/Applications y abre AirMeet. No usa sudo.
set -euo pipefail
cd "$(dirname "$0")"

bash build.sh

DEST="$HOME/Applications/AirMeet.app"
mkdir -p "$HOME/Applications"
pkill -x AirMeet 2>/dev/null && sleep 0.5 || true
rm -rf "$DEST"
cp -R build/AirMeet.app "$DEST"
open "$DEST"

echo "Instalado en $DEST"
echo "Log en vivo:  tail -f ~/Library/Logs/AirMeet.log"
