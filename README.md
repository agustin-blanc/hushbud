# AirMeet

Mute and unmute **Google Meet** on macOS by pressing your **AirPods** stem (or the Digital Crown on AirPods Max), just like on iPhone. Free, local, no dependencies.

> **Not affiliated with, endorsed by, or sponsored by Google or Apple.** Google Meet and Google Chrome are trademarks of Google LLC. AirPods and macOS are trademarks of Apple Inc.

On macOS, pressing the stem during a Meet call only shows *"Cannot Control Mic with AirPods"*, because browsers don't support the gesture. AirMeet receives the gesture through Apple's `AVAudioApplication` API (macOS 14+) and sends `Cmd+D`, Meet's own mic shortcut, to the Meet tab, so Meet's mute button always stays in sync. It runs in the background with no Dock icon.

## Compatibility

- **macOS** 14 Sonoma or later. Call detection needs 14.2+; on 14.0–14.1 the mic stays open while AirMeet runs.
- **AirPods:** AirPods (3rd gen and later), AirPods Pro (all generations), AirPods Max. Not AirPods 1st/2nd gen (no stem press). The gesture is whatever you set for *Mute & Unmute* in your AirPods settings (a single press by default).
- **Browsers:** Google Chrome (Stable, Beta, Dev, Canary), Microsoft Edge, Brave, Chromium, Safari (and Safari Technology Preview).

## Install

You need the Command Line Tools: check with `xcode-select -p`, or install them with `xcode-select --install`.

```bash
git clone https://github.com/agustin-blanc/airmeet.git ~/AirMeet
cd ~/AirMeet
bash install.sh
```

The app is installed to `~/Applications/AirMeet.app`. No `sudo` needed.

## Permissions

In **System Settings › Privacy & Security**:

| Permission | Where | When |
|---|---|---|
| **Microphone** | Microphone › AirMeet | Asked on first launch |
| **Accessibility** | Accessibility › AirMeet | Needed to send `Cmd+D`. If AirMeet isn't listed, click `+` and pick `~/Applications/AirMeet.app` |
| **Automation** | Automation › AirMeet › your browser and System Events | Asked on the first stem press: click *Allow* |

After granting Accessibility, restart AirMeet: `pkill -x AirMeet; open ~/Applications/AirMeet.app`.

> AirMeet is ad hoc signed, so macOS may forget its permissions after a rebuild. If it stops working after an update, remove AirMeet from Accessibility (`−`) and add it again.

## Usage

1. Connect your AirPods and select them as the input in System Settings › Sound.
2. Join a Google Meet call in a supported browser.
3. Press the stem: Meet mutes or unmutes and you go back to the app you were using.

Live log: `tail -f ~/Library/Logs/AirMeet.log`

## Launch at login

```bash
bash autostart.sh on     # enable (per-user LaunchAgent)
bash autostart.sh off    # disable
```

macOS lists it under System Settings › General › Login Items.

## Update

```bash
cd ~/AirMeet && git pull && bash install.sh
```

## Uninstall

```bash
bash uninstall.sh
```

This removes the LaunchAgent, the app and its logs, and resets its permissions.

## Privacy

- AirMeet never records, stores or sends audio. Every mic sample is discarded in memory.
- No network access, no analytics.
- The mic opens only while another app is using it, for example during a call. Outside calls you won't see the orange mic indicator, and your AirPods keep their full audio quality. If you mute in Meet and the browser releases the mic, AirMeet keeps it open while a Meet tab is open so the next press can unmute.

## Troubleshooting

- **"Cannot Control Mic with AirPods" still appears.** macOS is sending the gesture to the browser instead of AirMeet. Check the log. Then try restarting AirMeet with the call already running: `pkill -x AirMeet; open ~/Applications/AirMeet.app`. You can also try keeping the mic always open: `open ~/Applications/AirMeet.app --args --always-on`.
- **Nothing happens on press.** Check the Accessibility and Automation permissions. The log names the missing one.
- **Safari opens the bookmark dialog instead of muting.** Safari did not pass `Cmd+D` to Meet. Please open an issue.
- **Managed (work) Mac.** Device management (MDM) may block granting Accessibility or Automation to self-built apps.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE)
