# Hushbud privacy policy

Last updated: 2026-12-12

Hushbud (the Mac app and the Chrome extension) does not collect, store, sell or share any personal data.

## What the Chrome extension does

- It runs only on `https://meet.google.com/*`.
- It finds Google Meet's microphone button, clicks it when the Hushbud app asks, and reads whether it shows the microphone as muted.
- It sends exactly two values, "a Meet call is on" and "the microphone is muted", to the Hushbud app installed on the same Mac, through Chrome native messaging.
- It does not read, record or transmit audio, video, chat, page content, contacts, browsing history or any other data.
- It makes no network requests and contains no analytics or tracking.

## What the Mac app does

- It reads the macOS system log lines that bluetoothd writes when an AirPods stem is pressed, only while a Meet call is on.
- It does not use the microphone and never records audio.
- It writes a local log file at `~/Library/Logs/Hushbud.log`. That file stays on the Mac.
- It makes no network requests and contains no analytics or tracking.

## Contact

Questions: open an issue at https://github.com/agustin-blanc/hushbud/issues.

Hushbud is not affiliated with, endorsed by, or sponsored by Google or Apple.
