# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Safari and Safari Technology Preview support.

## [0.1.0] - 2026-12-12

### Added

- Mute/unmute Google Meet with the AirPods mute gesture (stem press, or Digital Crown on AirPods Max) on macOS 14+.
- Support for Google Chrome (Stable, Beta, Dev, Canary), Microsoft Edge, Brave and Chromium.
- Call detection (macOS 14.2+): the mic opens only while another app is capturing audio, so there is no permanent orange indicator and no Bluetooth audio downgrade. `--always-on` keeps the mic open.
- Focus returns to the previously active app after each press.
- Log at `~/Library/Logs/AirMeet.log`, rotated at 1 MB.
- Install, launch-at-login (LaunchAgent) and uninstall scripts.
- CI build on GitHub Actions.

[Unreleased]: https://github.com/agustin-blanc/airmeet/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/agustin-blanc/airmeet/releases/tag/v0.1.0
