#!/bin/bash
# Removes AirMeet completely: LaunchAgent, app, logs and its privacy permissions.
set -uo pipefail

bash "$(dirname "$0")/autostart.sh" off >/dev/null 2>&1 || true
pkill -x AirMeet 2>/dev/null || true
rm -rf "$HOME/Applications/AirMeet.app"
rm -f "$HOME/Library/Logs/AirMeet.log" "$HOME/Library/Logs/AirMeet.log.1"
for service in Microphone Accessibility AppleEvents; do
  tccutil reset "$service" com.local.airmeet >/dev/null 2>&1 || true
done

echo "AirMeet uninstalled."
