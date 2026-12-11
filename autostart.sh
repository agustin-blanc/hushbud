#!/bin/bash
# Activa/desactiva el arranque automático al iniciar sesión (LaunchAgent de usuario, sin sudo).
# Uso: bash autostart.sh on|off
set -euo pipefail

LABEL=com.local.airmeet
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
BIN="$HOME/Applications/AirMeet.app/Contents/MacOS/AirMeet"
DOMAIN="gui/$(id -u)"

case "${1:-}" in
  on)
    [[ -x "$BIN" ]] || { echo "Primero corré: bash install.sh"; exit 1; }
    mkdir -p "$HOME/Library/LaunchAgents"
    cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$BIN</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>ProcessType</key>
    <string>Interactive</string>
</dict>
</plist>
EOF
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    pkill -x AirMeet 2>/dev/null && sleep 0.5 || true
    launchctl bootstrap "$DOMAIN" "$PLIST"
    echo "Arranque automático ACTIVADO ($PLIST)."
    ;;
  off)
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    echo "Arranque automático DESACTIVADO."
    ;;
  *)
    echo "Uso: bash autostart.sh on|off"; exit 1
    ;;
esac
