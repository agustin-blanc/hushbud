# Security

## Reporting a vulnerability

Please don't open a public issue for security problems. Report them privately through [GitHub's private vulnerability reporting](https://github.com/agustin-blanc/hushbud/security/advisories/new). You'll get a reply within a week, and a fix will be released as soon as it's ready, crediting you unless you'd rather not.

## Supported versions

Only the latest release gets security fixes. Update with `brew upgrade hushbud`.

## What Hushbud can reach

- The app listens to the system log for the AirPods press, and talks to the browser extension through a socket only your user can open (`~/Library/Application Support/Hushbud/hushbud.sock`, permissions 0600).
- The native messaging host accepts only the Chrome Web Store extension ID, plus IDs you add yourself with `DevExtensionIDs`.
- Microphone access is only requested if you turn on **Hide macOS Banner**, and the audio is discarded without being stored or sent.
- Nothing is sent over the network, except opening the Chrome Web Store or GitHub when you click a menu item. See [PRIVACY.md](PRIVACY.md).
