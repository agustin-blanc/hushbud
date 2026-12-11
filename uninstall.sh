#!/bin/bash
# Removes Hushbud completely: LaunchAgent, app, logs and its privacy permissions.
set -uo pipefail

bash "$(dirname "$0")/autostart.sh" off >/dev/null 2>&1 || true
pkill -x Hushbud 2>/dev/null || true
rm -rf "$HOME/Applications/Hushbud.app"
rm -f "$HOME/Library/Logs/Hushbud.log" "$HOME/Library/Logs/Hushbud.log.1"
for service in Microphone Accessibility AppleEvents; do
  tccutil reset "$service" io.github.agustin-blanc.hushbud >/dev/null 2>&1 || true
done

echo "Hushbud uninstalled."
