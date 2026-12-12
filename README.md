# Hushbud

![Hushbud: mute Google Meet with your AirPods](store/social-preview-1280x640.png)

Mute and unmute **Google Meet** in Chrome by pressing your **AirPods** stem (or the Digital Crown on AirPods Max), just like on iPhone. Free, local, lightweight.

> **Not affiliated with, endorsed by, or sponsored by Google or Apple.** Google Meet and Google Chrome are trademarks of Google LLC. AirPods and macOS are trademarks of Apple Inc.

## How it works

On macOS, pressing the stem during a Meet call only plays a "rejected" chime: macOS does not hand the AirPods mute gesture to browsers, and on recent versions not to any third-party app either. It still records each press in the system log. Hushbud has two parts:

- **Hushbud app** (native Swift, about 1 MB, no Dock icon). During a Meet call it follows the system log for AirPods presses and asks the extension to toggle the mic. It then plays macOS's Tink sound: as is when unmuted, one octave lower when muted.
- **Hushbud Chrome extension.** It clicks Meet's own mic button, so Meet always shows the real state, and tells the app whether a call is on and whether you're muted. Your windows don't move and the keyboard focus doesn't matter.

They talk through Chrome's native messaging, which only lets the Hushbud extension reach the app. No network ports are opened.

## Compatibility

- **macOS** 14 or later. Tested on macOS 26.
- **Administrator account** on the Mac: reading the system log needs one.
- **AirPods:** AirPods (3rd gen and later), AirPods Pro (all generations), AirPods Max. Not AirPods 1st/2nd gen. The gesture is whatever you set for *Mute & Unmute* in your AirPods settings (a single press by default).
- **Browser:** Google Chrome.

## Install

Hushbud has **two parts and you need both**: the Mac app and the Chrome extension. The app alone does nothing.

### 1. Install and start the app

In Terminal:

```bash
brew install agustin-blanc/tap/hushbud
brew services start hushbud      # starts now and at every login
```

Homebrew builds Hushbud from source; it needs the Command Line Tools (`xcode-select --install`). Hushbud registers itself with Chrome when it starts.

### 2. Add the Chrome extension

Until it is on the Chrome Web Store, load it from the app's folder:

1. Copy the folder path to the clipboard. In Terminal:
   ```bash
   echo -n "$(brew --prefix)/opt/hushbud/extension" | pbcopy
   ```
2. In Chrome, open `chrome://extensions` and turn on **Developer mode** (top right).
3. Click **Load unpacked**. In the dialog press `Cmd+Shift+G`, paste (`Cmd+V`) and click **Open**.
4. Reload any open Google Meet tab.

### 3. Check that it works

1. Join a Google Meet call in Chrome (a test call at [meet.new](https://meet.new) is fine).
2. Press your AirPods stem. Meet's mic button should switch, and a moment later you hear a Tink.

Nothing happens? See [Troubleshooting](#troubleshooting).

### From source (instead of Homebrew)

```bash
git clone https://github.com/agustin-blanc/hushbud.git ~/Hushbud
cd ~/Hushbud
bash install.sh                 # app in ~/Applications
bash autostart.sh on            # optional: start at login
```

Then do steps 2 and 3, loading the folder `~/Hushbud/extension`.

## Permissions

None. Hushbud doesn't use the microphone, Accessibility or Automation. The Chrome extension only runs on `meet.google.com` and only asks for native messaging.

## Usage

Join a Google Meet call in Chrome and press the stem. Meet mutes or unmutes. You hear macOS's own chime, then about 0.4 s later a low Tink (muted) or a normal Tink (unmuted).

Live log: `tail -f ~/Library/Logs/Hushbud.log`

Test without AirPods during a call: `pkill -USR1 -x Hushbud` simulates a press.

Confirmation sounds are on by default. To turn them off (or back on), no restart needed:

```bash
defaults write io.github.agustin-blanc.hushbud ConfirmationSounds -bool false   # off
defaults write io.github.agustin-blanc.hushbud ConfirmationSounds -bool true    # on
```

## Update

```bash
brew upgrade hushbud && brew services restart hushbud     # Homebrew
cd ~/Hushbud && git pull && bash install.sh                # from source
```

After an update, click the reload icon of the extension in `chrome://extensions`.

## Uninstall

```bash
brew services stop hushbud && /opt/homebrew/opt/hushbud/Hushbud.app/Contents/MacOS/Hushbud --uninstall && brew uninstall hushbud   # Homebrew
bash uninstall.sh                                                                                                                       # from source
```

Then remove the extension in `chrome://extensions`.

## Privacy

- Hushbud doesn't use the microphone and never records audio.
- It reads only the system log lines that bluetoothd writes for AirPods mute presses.
- No network access, no analytics. The extension sends the app two values only: whether a Meet call is on, and whether you're muted.

## Troubleshooting

Check the log first: `tail -n 50 ~/Library/Logs/Hushbud.log`. A working setup shows, in this order: `Registered with Chrome` (only the first time, or after the app moved), `Chrome extension connected`, `Meet call detected` and `Listening for AirPods presses`.

- **"not an administrator".** Reading the system log needs an administrator account.
- **"Chrome extension connected" never appears.** The extension is missing or can't reach the app.
  - Is the app running? Run `brew services start hushbud`.
  - Is the extension loaded? Open `chrome://extensions`: Hushbud must be there and turned on. If it shows an error, click **Remove** and load it again (step 2 above). Then reload the Meet tab.
  - On a managed Mac, IT may block Chrome native messaging hosts.
- **"press ignored: no Meet call".** Reload the Meet tab so the extension can see it.
- **No presses in the log at all.** Run `log stream --predicate 'process == "bluetoothd" AND eventMessage CONTAINS "Software Mute"'` and press the stem. If no line appears, macOS no longer logs the press, so please open an issue.

## Privacy policy

See [PRIVACY.md](PRIVACY.md).

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE)
