# AGENTS.md

Guidance for AI coding agents (and humans) working on Hushbud, or helping someone install it.

## What Hushbud is

A macOS utility that mutes and unmutes Google Meet in Chrome when the user presses their AirPods stem. Two parts, **both required**:

- **App** (`Sources/`, Swift, macOS 14+): a menu bar app with no Dock icon. Its icon shows the state (no call, mic on, muted, not connected to Chrome). During a Meet call it follows the system log (`log stream`) for bluetoothd's "Received Software Mute" line, which macOS writes for every press.
- **Chrome extension** (`extension/`, Manifest V3): clicks Meet's own mic button and reports whether a call is on and whether the mic is muted.

They talk through Chrome native messaging. The app binary also acts as the native messaging host: Chrome launches it with a `chrome-extension://` argument, and in that mode it only relays bytes to the running app over a Unix socket (`~/Library/Application Support/Hushbud/hushbud.sock`).

## Helping a user install it

Walk through these in order and confirm each one before moving on. Most failed setups skipped step 3.

1. **Requirements.** macOS 14 or later, an administrator account (needed to read the system log), Google Chrome, and AirPods 3rd gen or later, any AirPods Pro, or AirPods Max.
2. **App.** `brew install agustin-blanc/tap/hushbud`, then `open "$(brew --prefix)/opt/hushbud/Hushbud.app"`. It appears in the menu bar and asks once to open at login: answer **Open at Login**. (`brew services start hushbud` also works.)
3. **Extension.** Install it from the Chrome Web Store: https://chromewebstore.google.com/detail/cigjdpdhaegbgcglpafncacgooejapjg (**Add to Chrome**), then reload any open Meet tab.
4. **Check.** Join a call (for example at https://meet.new). The menu bar icon turns filled. Press the stem: Meet's mic button switches, the icon gets a slash and a Tink plays.

### Diagnosing

Start with the menu bar icon: an outline with an x means the app can't reach the extension (Chrome closed, or extension missing or off). No icon at all means the app isn't running (or a MacBook notch hides it).

Then read `~/Library/Logs/Hushbud.log` (`tail -n 50`). A working setup logs, in order:

| Log line | Means |
| --- | --- |
| `Registered with Chrome` | The app wrote the native messaging host manifest (only when it was missing or out of date). |
| `Chrome extension connected` | The extension reached the app. |
| `Meet call detected` | A Meet tab reported an active call. |
| `Listening for AirPods presses` | The app is following the system log. |

| Symptom | Fix |
| --- | --- |
| No `Chrome extension connected` | Extension not installed or turned off. Check `chrome://extensions`, install it from the Chrome Web Store if missing, reload the Meet tab. Check the app is running (menu bar icon, or `pgrep -x Hushbud`). |
| App still the old version after `brew upgrade` | Quit it from the menu and open it again: `pkill -x Hushbud; open "$(brew --prefix)/opt/hushbud/Hushbud.app"`. |
| `not an administrator` | The macOS account must be an administrator. |
| `press ignored: no Meet call` | Reload the Meet tab. |
| Presses never show up | Run `log stream --predicate 'process == "bluetoothd" AND eventMessage CONTAINS "Software Mute"'` and press the stem. No output means macOS stopped logging it; open an issue. |
| Several Chrome profiles | Supported: each profile is its own connection (`#1`, `#2` in the log); presses go to the profile whose Meet call started last. |
| Managed (work) Mac | IT policy may block native messaging hosts (`NativeMessagingAllowlist`). Nothing to fix locally. |

Simulate a press without AirPods during a call: `pkill -USR1 -x Hushbud`.

Never suggest `sudo`, disabling SIP, or granting Accessibility or Automation permissions: Hushbud needs none of them. Microphone permission is only for the optional *Hide macOS Banner* setting (hides macOS's "Cannot Control Mic with AirPods" banner); suggest it only if the user wants that. Homebrew releases are signed with the project's certificate, so macOS keeps the permission across updates; a copy built locally (ad hoc signed) is asked again after each build.

## Working on the code

- **Build:** `bash build.sh` (needs Xcode Command Line Tools; signs ad hoc unless `HUSHBUD_SIGN_IDENTITY` is set). Output: `build/Hushbud.app` and `build/hushbud-extension.zip` (the Chrome Web Store upload, without the manifest `key`).
- **Tests:** `build/Hushbud.app/Contents/MacOS/Hushbud --selftest`. CI (`.github/workflows/build.yml`) builds, runs the self-test and checks the plist, manifest, shell and JavaScript syntax on every push.
- **Run locally:** `bash install.sh` installs to `~/Applications`; logs go to `~/Library/Logs/Hushbud.log`.

### Layout

| File | Role |
| --- | --- |
| `Sources/main.swift` | Entry point: native host mode, `--selftest`, `--uninstall`, or the app. |
| `Sources/Core.swift` | State, press filtering (debounce), toggle requests, confirmation sounds. Publishes the status to the menu bar. |
| `Sources/MenuBar.swift` | Menu bar icon and menu; first-run "open at login" question; reminder when Chrome is open but the extension never connects. |
| `Sources/LoginItem.swift` | Open at login: a LaunchAgent pointing at the stable app path. |
| `Sources/BannerGuard.swift` | Optional *Hide macOS Banner*: during a call, records (and discards) from the Bluetooth mic another app already uses, with a mute handler registered, so macOS skips its banner. |
| `Sources/PressWatcher.swift` | Runs and restarts `log stream`, detects press lines. |
| `Sources/Bridge.swift` | Unix socket server the native host relays to. |
| `Sources/NativeHost.swift` | Relay between Chrome (stdin/stdout) and the socket. |
| `Sources/Install.swift` | Writes the native messaging host manifest (with the allowed extension IDs) for Chrome, and for each other supported Chromium browser that is installed (`Browser.all`). |
| `extension/background.js` | Native port, tracks Meet tabs, forwards toggles. |
| `extension/content.js` | Finds and clicks Meet's mic button, reports state. |

### Conventions

- English only in code, comments, docs and commit messages.
- No third-party dependencies, no network access, no analytics.
- No macOS permission prompts by default (TCC); the only exception is the opt-in *Hide macOS Banner* (microphone). No network access (*Check for Updates…* only opens the releases page in the browser).
- Menu bar icons are template images in `Assets/MenuBar*.png` (18 pt plus @2x), drawn from the app icon's glyph by `tools/make_menubar_icons.py` (needs numpy, opencv-python, Pillow).
- Update `CHANGELOG.md` (Keep a Changelog) with every user-visible change. Version lives in `Info.plist` (app) and `extension/manifest.json` (extension).
- **Extension ID.** The app lets only the Chrome Web Store extension (`cigjdpdhaegbgcglpafncacgooejapjg`, `NativeHostManifest.storeExtensionID`) connect. To work on an unpacked copy of `extension/` (its `key` gives it the ID `gagecndfnkflgmedncohmjocdfplnepj`), allow it on your Mac: `defaults write io.github.agustin-blanc.hushbud DevExtensionIDs -array gagecndfnkflgmedncohmjocdfplnepj`, then restart the app. `build/hushbud-extension.zip` is the store upload (without `key`).
- **Releases:** publishing a GitHub release makes CI build, sign with the project's self-signed certificate (secrets `HUSHBUD_SIGNING_P12`, `HUSHBUD_SIGNING_PASSWORD`; not an Apple certificate, no notarization) and attach `Hushbud-<version>.zip` (`Hushbud.app` + `extension/`). Same certificate every release, so macOS permissions (microphone) survive updates.
- The Homebrew formula lives in [agustin-blanc/homebrew-tap](https://github.com/agustin-blanc/homebrew-tap). It installs that zip (HEAD builds from source); a release needs its `url` and `sha256` updated.
