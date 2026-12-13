# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.5.0] - 2026-12-13

### Added

- Other Chromium browsers: Hushbud now also registers with Arc, Brave, Microsoft Edge, Vivaldi, Chromium and Chrome Beta/Canary when they are installed, so the Chrome Web Store extension can reach it there too. Not tested yet in those browsers; reports welcome in issue #1.

### Changed

- The "can't reach its extension" reminder now also appears when one of those browsers is open, and names it.

## [0.4.1] - 2026-12-13

### Fixed

- *Hide macOS Banner* holds the AirPods mic steadier: it reopens it right away when macOS resets audio, and waits a few seconds before closing it when Meet lets go for a moment. Before, the banner could still show in the first seconds after turning the option on.

## [0.4.0] - 2026-12-13

The Chrome extension is now on the [Chrome Web Store](https://chromewebstore.google.com/detail/cigjdpdhaegbgcglpafncacgooejapjg).

### Changed

- Install the extension from the Chrome Web Store (*Add to Chrome*) instead of loading it unpacked. *Get the Chrome Extension…* in the menu and the reminder open the store page.
- The app lets only the Chrome Web Store extension connect. Developers can allow an unpacked copy with `defaults write io.github.agustin-blanc.hushbud DevExtensionIDs -array <id>`.
- Release zips and the Homebrew formula no longer include the extension folder.
- Website: [agustin-blanc.github.io/hushbud](https://agustin-blanc.github.io/hushbud/).
- Extension 0.2.2: renamed "Hushbud – Mute for Google Meet™" to follow Google's and Apple's trademark rules (Google product names only as "for …"; no Apple product names in a product name).

## [0.3.3] - 2026-12-13

### Added

- If Chrome is open but the extension hasn't connected for two minutes, Hushbud says so once and offers the install page (*Later* or *Don't Remind Me* to skip).
- `tools/make_menubar_icons.py` redraws the menu bar icons from the app icon.

## [0.3.2] - 2026-12-12

### Changed

- Releases are built and signed by GitHub Actions with the project's own code-signing certificate, and attached as `Hushbud-<version>.zip`. Homebrew installs that app instead of compiling it: faster, no Command Line Tools needed, and macOS keeps Hushbud's microphone permission (for *Hide macOS Banner*) across updates. Updating from 0.3.1 asks for it one last time.

## [0.3.1] - 2026-12-12

### Changed

- CI uses `actions/checkout@v7` and `actions/upload-artifact@v7` (Node 24).

### Fixed

- Building from source (`install.sh`) on a Mac whose Command Line Tools include a newer macOS SDK than their compiler supports: `build.sh` now uses the SDK that matches the running macOS.
- Several Chrome profiles with the extension (for example personal and work): Hushbud now keeps each profile's state apart and sends presses only to the profile in the Meet call. Before, a profile without a call could make Hushbud think the call had ended, so presses got lost and the icon flickered.

## [0.3.0] - 2026-12-12

### Added

- Menu bar icon that follows Meet: outline (no call), filled (mic on), slashed (muted), outline with an x (not connected to Chrome).
- Its menu: status, confirmation sounds on/off, Open at Login, Check for Updates… (opens the releases page; the app still never connects to the internet), Help…, Quit.
- Optional *Hide macOS Banner* (off by default, macOS 14.2+): hides macOS's "Cannot Control Mic with AirPods" banner on each press. During a call it opens the AirPods mic Meet is already using and throws the audio away; needs microphone permission.
- On first launch, Hushbud asks once whether to open at login. It uses a LaunchAgent pointing at the stable Homebrew path, so it survives `brew upgrade`. `brew services` keeps working and is shown in the menu.

### Changed

- Install: open the app (`open "$(brew --prefix)/opt/hushbud/Hushbud.app"`) instead of `brew services start hushbud`.
- `Hushbud --uninstall` also removes the open-at-login entry; `uninstall.sh` also removes the settings.
- Extension 0.2.1: named "Hushbud: Mute Google Meet with AirPods" so it is easier to find in the Chrome Web Store, with a clearer summary.
- Clearer install steps in the README, with a check that it works, and an `AGENTS.md` with setup, troubleshooting and contributor notes for AI agents and humans.

## [0.2.1] - 2026-12-12

### Added

- The app accepts the Chrome Web Store build of the extension, as well as the unpacked one.
- App and extension icon (white earbud on a pink-to-violet macOS-style square).
- Chrome Web Store materials: `store/` (listing texts, screenshot, promo tile) and `PRIVACY.md`. `build.sh` now packages a store-ready zip without the manifest `key`.

## [0.2.0] - 2026-12-12

Hushbud 0.2 is a redesign, after testing 0.1 on a real Mac showed that macOS rejects the AirPods mute gesture for third-party apps.

### Added

- Chrome extension (`extension/`) that clicks Meet's mic button and reports whether a call is on and whether the mic is muted. Connected to the app through Chrome native messaging (the app registers itself with Chrome on launch).
- AirPods presses are read from the system log (bluetoothd's "Received Software Mute" line), only during Meet calls. Needs an administrator account.
- Confirmation sound after each toggle, using macOS's built-in sounds: Tink when unmuted and the same Tink played at half speed (one octave lower) when muted, about 0.4 s after the press so it doesn't overlap the system chime. On by default; can be turned off with `defaults write io.github.agustin-blanc.hushbud ConfirmationSounds -bool false`.
- `--selftest`, `--uninstall`, and `pkill -USR1 -x Hushbud` to simulate a press. The native-messaging shim ignores that signal, so the Chrome connection stays up.

### Changed

- No permissions needed anymore: Hushbud no longer uses the microphone, Accessibility or Automation.
- Source split into several files; all state lives on one serial queue (nothing blocks the main thread).

### Removed

- The AVAudioApplication gesture path, call detection through Core Audio, the Accessibility and AppleScript/Cmd+D ways of toggling Meet, and Safari/Edge/Brave support (Chrome only for now).

## [0.1.0] - 2026-12-12

### Added

- Mute/unmute Google Meet with the AirPods mute gesture (stem press, or Digital Crown on AirPods Max) on macOS 14+.
- Support for Google Chrome (Stable, Beta, Dev, Canary), Microsoft Edge, Brave, Chromium, Safari and Safari Technology Preview.
- Call detection (macOS 14.2+): the mic opens only while another app is capturing audio, so there is no permanent orange indicator and no Bluetooth audio downgrade. `--always-on` keeps the mic open.
- Focus returns to the previously active app after each press.
- Log at `~/Library/Logs/Hushbud.log`, rotated at 1 MB.
- Install, launch-at-login (LaunchAgent) and uninstall scripts.
- CI build on GitHub Actions.

[Unreleased]: https://github.com/agustin-blanc/hushbud/compare/v0.5.0...HEAD
[0.5.0]: https://github.com/agustin-blanc/hushbud/compare/v0.4.1...v0.5.0
[0.4.1]: https://github.com/agustin-blanc/hushbud/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/agustin-blanc/hushbud/compare/v0.3.3...v0.4.0
[0.3.3]: https://github.com/agustin-blanc/hushbud/compare/v0.3.2...v0.3.3
[0.3.2]: https://github.com/agustin-blanc/hushbud/compare/v0.3.1...v0.3.2
[0.3.1]: https://github.com/agustin-blanc/hushbud/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/agustin-blanc/hushbud/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/agustin-blanc/hushbud/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/agustin-blanc/hushbud/releases/tag/v0.2.0
[0.1.0]: https://github.com/agustin-blanc/hushbud/releases/tag/v0.1.0
