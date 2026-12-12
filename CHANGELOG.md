# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- Hushbud now presses Meet's mic button through the macOS Accessibility API: no window switching, no dependence on keyboard focus, and no browser settings to change. Bringing the tab to the front and sending `Cmd+D` remains the fallback.

### Fixed

- Cmd+D could be sent before the browser came to the front, so it reached the previous app instead of Meet. Hushbud now waits until the browser is frontmost and skips the shortcut if it never gets there.
- After an AppleScript error the log no longer says "No Google Meet tab found".
- Only the first press worked: when Meet changed its mic state, macOS started sending the gesture to the browser. Hushbud now reopens its mic after each toggle and whenever another app starts using the mic, so it stays the gesture target.
- Hushbud now mirrors the mute state requested by each AirPods press in its own input-mute state, as macOS expects from the app that handles the gesture.
- Meet's mic button was sometimes not found in time: the browser's accessibility tree is now kept ready for the whole call.

## [0.1.0] - 2026-12-12

### Added

- Mute/unmute Google Meet with the AirPods mute gesture (stem press, or Digital Crown on AirPods Max) on macOS 14+.
- Support for Google Chrome (Stable, Beta, Dev, Canary), Microsoft Edge, Brave, Chromium, Safari and Safari Technology Preview.
- Call detection (macOS 14.2+): the mic opens only while another app is capturing audio, so there is no permanent orange indicator and no Bluetooth audio downgrade. `--always-on` keeps the mic open.
- Focus returns to the previously active app after each press.
- Log at `~/Library/Logs/Hushbud.log`, rotated at 1 MB.
- Install, launch-at-login (LaunchAgent) and uninstall scripts.
- CI build on GitHub Actions.

[Unreleased]: https://github.com/agustin-blanc/hushbud/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/agustin-blanc/hushbud/releases/tag/v0.1.0
