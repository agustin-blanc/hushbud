#!/bin/bash
# Removes Hushbud completely: LaunchAgent, app, logs, Chrome registration and old permissions.
# Remove the Chrome extension yourself in chrome://extensions.
set -uo pipefail

bash "$(dirname "$0")/autostart.sh" off >/dev/null 2>&1 || true
pkill -x Hushbud 2>/dev/null || true
rm -rf "$HOME/Applications/Hushbud.app"
rm -f "$HOME/Library/Logs/Hushbud.log" "$HOME/Library/Logs/Hushbud.log.1"
rm -f "$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts/io.github.agustin_blanc.hushbud.json"
rm -rf "$HOME/Library/Application Support/Hushbud"
defaults delete io.github.agustin-blanc.hushbud >/dev/null 2>&1 || true  # Settings (sounds, first-run question).
for service in Microphone Accessibility AppleEvents; do  # Granted by versions up to 0.1.x.
  tccutil reset "$service" io.github.agustin-blanc.hushbud >/dev/null 2>&1 || true
done

echo "Hushbud uninstalled."
