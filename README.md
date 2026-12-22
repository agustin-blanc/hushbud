# Hushbud: mute Google Meet with your AirPods on Mac

![Hushbud: mute Google Meet with your AirPods](store/social-preview-1280x640.png)

Mute and unmute **Google Meet** in Chrome by pressing your **AirPods** stem (or the Digital Crown on AirPods Max), just like on iPhone. A free, open-source macOS menu bar app plus a Chrome extension.

If your Mac says **“Cannot Control Mic with AirPods”** when you press the stem in Google Meet, this is the fix. [Why it happens](https://agustin-blanc.github.io/hushbud/cannot-control-mic/).

**Website:** [agustin-blanc.github.io/hushbud](https://agustin-blanc.github.io/hushbud/) · **Chrome extension:** [Chrome Web Store](https://chromewebstore.google.com/detail/cigjdpdhaegbgcglpafncacgooejapjg)

> **Not affiliated with, endorsed by, or sponsored by Google or Apple.** Google Meet and Google Chrome are trademarks of Google LLC. AirPods and macOS are trademarks of Apple Inc.

## How it works

On macOS, pressing the stem during a Meet call only plays a "rejected" chime: macOS does not hand the AirPods mute gesture to browsers, and on recent versions not to any third-party app either. It still records each press in the system log. Hushbud has two parts:

- **Hushbud app** (native Swift, under 1 MB, lives in the menu bar). During a Meet call it follows the system log for AirPods presses and asks the extension to toggle the mic. It then plays macOS's Tink sound: as is when unmuted, one octave lower when muted.
- **Hushbud Chrome extension.** It clicks Meet's own mic button, so Meet always shows the real state, and tells the app whether a call is on and whether you're muted. Your windows don't move and the keyboard focus doesn't matter.

They talk through Chrome's native messaging, which only lets the Hushbud extension reach the app. No network ports are opened.

## Compatibility

- **macOS** 14 or later. Tested on macOS 26.
- **Administrator account** on the Mac: reading the system log needs one.
- **AirPods:** AirPods (3rd gen and later), AirPods Pro (all generations), AirPods Max. Not AirPods 1st/2nd gen. The gesture is whatever you set for *Mute & Unmute* in your AirPods settings (a single press by default).
- **Browser:** Google Chrome. Arc, Brave, Microsoft Edge, Vivaldi, Chromium and Chrome Beta/Canary should work too, with the same extension from the Chrome Web Store, but they are not tested yet: if you use one, please [report how it goes](https://github.com/agustin-blanc/hushbud/issues/1). In Edge, turn on *Allow extensions from other stores* first.

## Install

Hushbud has **two parts and you need both**: the Mac app and the Chrome extension. The app alone does nothing.

### 1. Install and open the app

In Terminal:

```bash
brew install agustin-blanc/tap/hushbud
open "$(brew --prefix)/opt/hushbud/Hushbud.app"
```

Hushbud appears in the menu bar and asks once whether to open at login: choose **Open at Login**. It registers itself with Chrome when it starts.

Homebrew installs the app as built and signed by this repository's GitHub Actions (no Command Line Tools needed). Already using `brew services start hushbud`? That keeps working; the menu then shows *Open at Login (brew services)*.

### 2. Add the Chrome extension

1. Open [Hushbud on the Chrome Web Store](https://chromewebstore.google.com/detail/cigjdpdhaegbgcglpafncacgooejapjg) and click **Add to Chrome**.
2. Reload any open Google Meet tab.

### 3. Check that it works

1. Join a Google Meet call in Chrome (a test call at [meet.new](https://meet.new) is fine).
2. Press your AirPods stem. Meet's mic button should switch, and a moment later you hear a Tink.

Nothing happens? See [Troubleshooting](#troubleshooting).

### From source (instead of Homebrew)

```bash
git clone https://github.com/agustin-blanc/hushbud.git ~/Hushbud
cd ~/Hushbud
bash install.sh                 # app in ~/Applications, opens it
```

Then do steps 2 and 3.

## Permissions

None by default. Hushbud doesn't use Accessibility or Automation, and it only uses the microphone if you turn on *Hide macOS Banner* (see below). The Chrome extension only runs on `meet.google.com` and only asks for native messaging and scripting (to start working in Meet tabs that were already open).

## Usage

Join a Google Meet call in Chrome and press the stem. Meet mutes or unmutes. You hear macOS's own chime, then about 0.4 s later a low Tink (muted) or a normal Tink (unmuted).

The menu bar icon follows Meet, however you mute (AirPods, mouse or keyboard):

![Menu bar icons: no Meet call, mic on, muted, not connected to Chrome](store/menu-bar-icons.png)

| Icon | Meaning |
| --- | --- |
| Outline | Running, no Meet call. |
| Filled | In a call, mic on. A press mutes you. |
| Slashed | In a call, muted. A press unmutes you. |
| Outline with an x | Not connected to Chrome: Chrome is closed or the extension is missing. |

Its menu turns the confirmation sounds, *Open at Login* and *Hide macOS Banner* on or off, opens the releases page (*Check for Updates…*) and this guide (*Help…*), and quits Hushbud.

### Hide the macOS banner (optional)

On each press macOS plays a short "rejected" chime and shows a *Cannot Control Mic with AirPods* banner, because Chrome doesn't handle the AirPods mute gesture. Hushbud can't stop the chime, but it can hide the banner: turn on **Hide macOS Banner** in its menu (macOS 14.2 or later).

How it works: macOS skips the banner when another app that handles the gesture is also using the mic. So during a Meet call, if Meet is already using your AirPods mic, Hushbud opens that same mic too and throws the audio away. It never opens a mic that Meet isn't using, so your AirPods' sound quality doesn't change. It needs microphone permission, and during calls Hushbud appears in the list of apps using the microphone. Releases are signed with the project's own certificate, so macOS keeps the permission across updates (apps you build yourself are signed ad hoc, and macOS asks again after each build).

Live log: `tail -f ~/Library/Logs/Hushbud.log`

Test without AirPods during a call: `pkill -USR1 -x Hushbud` simulates a press.

## Update

```bash
brew upgrade hushbud && pkill -x Hushbud; open "$(brew --prefix)/opt/hushbud/Hushbud.app"   # Homebrew
cd ~/Hushbud && git pull && bash install.sh                                                  # from source
```

*Check for Updates…* in the menu shows the latest version. Hushbud itself never connects to the internet.

After an update, click the reload icon of the extension in `chrome://extensions`.

## Uninstall

```bash
brew services stop hushbud 2>/dev/null; pkill -x Hushbud; "$(brew --prefix)/opt/hushbud/Hushbud.app/Contents/MacOS/Hushbud" --uninstall && brew uninstall hushbud   # Homebrew
bash uninstall.sh                                                                                                                                                # from source
```

Then remove the extension in `chrome://extensions`.

## Privacy

- Hushbud doesn't use the microphone unless you turn on *Hide macOS Banner*. Even then it only opens the mic Meet is already using, during Meet calls, and throws the audio away: nothing is recorded, stored or sent.
- It reads only the system log lines that bluetoothd writes for AirPods mute presses.
- No network access, no analytics. The extension sends the app two values only: whether a Meet call is on, and whether you're muted.

## Troubleshooting

Check the log first: `tail -n 50 ~/Library/Logs/Hushbud.log`. A working setup shows, in this order: `Registered with Chrome` (only the first time, or after the app moved), `Chrome extension connected`, `Meet call detected` and `Listening for AirPods presses`.

- **"not an administrator".** Reading the system log needs an administrator account.
- **"Chrome extension connected" never appears.** The extension is missing or can't reach the app.
  - Is the app running? Its icon should be in the menu bar (on a MacBook with a notch, a full menu bar can hide it). If not, open it: `open "$(brew --prefix)/opt/hushbud/Hushbud.app"`.
  - Is the extension installed and on? Open `chrome://extensions`: Hushbud must be there and turned on. If not, [add it from the Chrome Web Store](https://chromewebstore.google.com/detail/cigjdpdhaegbgcglpafncacgooejapjg). Then reload the Meet tab.
  - On a managed Mac, IT may block Chrome native messaging hosts.
- **"press ignored: no Meet call".** Reload the Meet tab so the extension can see it.
- **No presses in the log at all.** Run `log stream --predicate 'process == "bluetoothd" AND eventMessage CONTAINS "Software Mute"'` and press the stem. If no line appears, macOS no longer logs the press, so please open an issue.

## Privacy policy

See [PRIVACY.md](PRIVACY.md).

## Alternatives

Hushbud only does Google Meet. To mute your Mac's microphone in every app, look at Mic Drop, Mutify or Muffle. MeetPods, AirPods Meet Mute and PinchMute also bring the AirPods press to Google Meet. The website has a [comparison](https://agustin-blanc.github.io/hushbud/#compare-title) with prices and permissions.

## Contributing

If Hushbud saves you a click, a ⭐ on GitHub helps other people find it.

Bug reports, ideas and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to build, test and send a change; questions and ideas go to [Discussions](https://github.com/agustin-blanc/hushbud/discussions).

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE)
