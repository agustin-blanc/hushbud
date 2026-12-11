#!/bin/bash
# Desinstala AirMeet por completo: LaunchAgent, app, log y sus permisos.
set -uo pipefail

bash "$(dirname "$0")/autostart.sh" off >/dev/null 2>&1 || true
pkill -x AirMeet 2>/dev/null || true
rm -rf "$HOME/Applications/AirMeet.app"
rm -f "$HOME/Library/Logs/AirMeet.log"
for s in Microphone Accessibility AppleEvents; do
  tccutil reset "$s" com.local.airmeet >/dev/null 2>&1 || true
done

echo "AirMeet desinstalado."
