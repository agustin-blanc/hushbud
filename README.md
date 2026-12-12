# Hushbud

Mute and unmute **Google Meet** on macOS by pressing your **AirPods** stem (or the Digital Crown on AirPods Max), just like on iPhone. Free, local, no dependencies.

> **Not affiliated with, endorsed by, or sponsored by Google or Apple.** Google Meet and Google Chrome are trademarks of Google LLC. AirPods and macOS are trademarks of Apple Inc.

On macOS, pressing the stem during a Meet call only shows *"Cannot Control Mic with AirPods"*, because browsers don't support the gesture. Hushbud receives the gesture through Apple's `AVAudioApplication` API (macOS 14+) and sends `Cmd+D`, Meet's own mic shortcut, to the Meet tab, so Meet's mute button always stays in sync. It runs in the background with no Dock icon.

## Compatibility

- **macOS** 14 Sonoma or later. Call detection needs 14.2+; on 14.0–14.1 the mic stays open while Hushbud runs.
- **AirPods:** AirPods (3rd gen and later), AirPods Pro (all generations), AirPods Max. Not AirPods 1st/2nd gen (no stem press). The gesture is whatever you set for *Mute & Unmute* in your AirPods settings (a single press by default).
- **Browsers:** Google Chrome (Stable, Beta, Dev, Canary), Microsoft Edge, Brave, Chromium, Safari (and Safari Technology Preview).

## Install

### With Homebrew (recommended)

```bash
brew install agustin-blanc/tap/hushbud
brew services start hushbud      # starts now and at every login
```

Homebrew builds Hushbud from source; it needs the Command Line Tools (`xcode-select --install`).

### From source

```bash
git clone https://github.com/agustin-blanc/hushbud.git ~/Hushbud
cd ~/Hushbud
bash install.sh
```

The app is installed to `~/Applications/Hushbud.app`. No `sudo` needed.

## Permissions

In **System Settings › Privacy & Security**:

| Permission | Where | When |
|---|---|---|
| **Microphone** | Microphone › Hushbud | Asked on first launch |
| **Accessibility** | Accessibility › Hushbud | Needed to send `Cmd+D`. If Hushbud isn't listed, click `+`, press `Cmd+Shift+G` and paste the path: `/opt/homebrew/opt/hushbud/Hushbud.app` (Homebrew; `/usr/local/opt/...` on Intel) or `~/Applications/Hushbud.app` (from source) |
| **Automation** | Automation › Hushbud › your browser and System Events | Asked on the first stem press: click *Allow* |

**Recommended for Chrome, Edge and Brave:** turn on *View › Developer › Allow JavaScript from Apple Events* in the browser. Hushbud then clicks Meet's mic button directly: no window switching, and it works whatever has keyboard focus. Without it, Hushbud brings the Meet tab to the front and sends `Cmd+D`, which only works when the page (not the address bar) has focus.

After granting Accessibility, restart Hushbud: `brew services restart hushbud` (Homebrew) or `pkill -x Hushbud; open ~/Applications/Hushbud.app` (from source).

> Hushbud is ad hoc signed, so macOS may forget its permissions after a rebuild. If it stops working after an update, remove Hushbud from Accessibility (`−`) and add it again.

## Usage

1. Connect your AirPods and select them as the input in System Settings › Sound.
2. Join a Google Meet call in a supported browser.
3. Press the stem: Meet mutes or unmutes and you go back to the app you were using.

Live log: `tail -f ~/Library/Logs/Hushbud.log`

## Launch at login

With Homebrew, `brew services start hushbud` already does this (`brew services stop hushbud` to turn it off). From source:

```bash
bash autostart.sh on     # enable (per-user LaunchAgent)
bash autostart.sh off    # disable
```

macOS lists it under System Settings › General › Login Items.

## Update

```bash
brew upgrade hushbud && brew services restart hushbud     # Homebrew
cd ~/Hushbud && git pull && bash install.sh                # from source
```

## Uninstall

```bash
brew services stop hushbud && brew uninstall hushbud      # Homebrew
bash uninstall.sh                                          # from source
```

`uninstall.sh` removes the LaunchAgent, the app and its logs, and resets its permissions.

## Privacy

- Hushbud never records, stores or sends audio. Every mic sample is discarded in memory.
- No network access, no analytics.
- The mic opens only while another app is using it, for example during a call. Outside calls you won't see the orange mic indicator, and your AirPods keep their full audio quality. If you mute in Meet and the browser releases the mic, Hushbud keeps it open while a Meet tab is open so the next press can unmute.

## Troubleshooting

- **"Cannot Control Mic with AirPods" still appears.** macOS is sending the gesture to the browser instead of Hushbud. Check the log. Then try restarting Hushbud with the call already running: `pkill -x Hushbud; open ~/Applications/Hushbud.app`. You can also try keeping the mic always open: `open ~/Applications/Hushbud.app --args --always-on`.
- **Nothing happens on press.** Check the Accessibility and Automation permissions. The log names the missing one.
- **Safari opens the bookmark dialog instead of muting.** Safari did not pass `Cmd+D` to Meet. Please open an issue.
- **Managed (work) Mac.** Device management (MDM) may block granting Accessibility or Automation to self-built apps.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE)
