# AirMeet

Silenciá y reactivá el micrófono de **Google Meet en Chrome** pulsando el tallo de tus **AirPods** (o la Digital Crown de los AirPods Max) en macOS — como en el iPhone. Gratis, local, sin dependencias.

**Compatibles:** AirPods 3, 4 y 5, AirPods Pro (todas las generaciones) y AirPods Max. No funciona con AirPods 1 y 2 (solo tienen doble toque). El gesto es el que tengas configurado para "Mute & Unmute" (por defecto, una pulsación).

Usa `AVAudioApplication.setInputMuteStateChangeHandler` (macOS 14+) para recibir el gesto y, con AppleScript, envía `Cmd+D` a la pestaña de Meet, así el botón de Meet queda sincronizado. Corre en segundo plano, sin icono en el Dock.

## Requisitos

- macOS 14 o posterior · AirPods compatibles (ver arriba) · Google Meet en Google Chrome
- Command Line Tools: `xcode-select -p` (si falla: `xcode-select --install`)

## Instalar

```bash
git clone https://github.com/agustin-blanc/airmeet.git ~/AirMeet
cd ~/AirMeet
bash install.sh
tail -f ~/Library/Logs/AirMeet.log    # ver cada pulsación y errores
```

Queda en `~/Applications/AirMeet.app`. No hace falta `sudo`.

## Permisos (Ajustes del Sistema › Privacidad y seguridad)

| Permiso | Dónde | Cuándo |
|---|---|---|
| **Micrófono** | Micrófono › AirMeet | Te lo pide al abrirla por primera vez |
| **Accesibilidad** | Accesibilidad › AirMeet | Necesario para enviar `Cmd+D`. Si no aparece, `+` y elegí `~/Applications/AirMeet.app` |
| **Automatización** | Automatización › AirMeet › Google Chrome y System Events | Te lo pide en la primera pulsación: “Permitir” |

Después de conceder Accesibilidad, reiniciá la app: `pkill -x AirMeet; open ~/Applications/AirMeet.app`.

> La firma es ad hoc: **cada vez que recompilás**, macOS puede olvidar los permisos. Si deja de andar tras un rebuild, quitá AirMeet de Accesibilidad (botón `−`) y volvé a agregarla.

## Probar

1. AirPods conectados y elegidos como entrada en Ajustes › Sonido.
2. Abrí una reunión de Meet en Chrome.
3. Pulsá el tallo (o la Digital Crown) → Meet debería silenciarse/activarse y volver a la app en la que estabas.
4. Mirá el log: `tail -f ~/Library/Logs/AirMeet.log`.

## Arranque automático

```bash
bash autostart.sh on     # activar (LaunchAgent en ~/Library/LaunchAgents)
bash autostart.sh off    # desactivar
```

macOS lo muestra en Ajustes › General › Ítems de inicio.

## Desinstalar

```bash
bash uninstall.sh
```

Quita el LaunchAgent, la app, el log y resetea sus permisos.

## Si sigue apareciendo “Cannot Control Mic with AirPods”

Significa que macOS le manda el gesto a Chrome y no a AirMeet. Probá, en este orden:

1. Reiniciar AirMeet **con la reunión ya abierta**: `pkill -x AirMeet; open ~/Applications/AirMeet.app`.
2. Cambiar el orden (abrir el micro antes de registrar el handler):
   `pkill -x AirMeet; open ~/Applications/AirMeet.app --args --engine-first`
3. Pendiente si nada funciona: probar `kAudioHardwarePropertyProcessInputMute` (CoreAudio).

## En un Mac del trabajo

Si el Mac está gestionado por IT (MDM), puede que no te deje conceder Accesibilidad o Automatización a apps propias.

## Licencia

MIT
