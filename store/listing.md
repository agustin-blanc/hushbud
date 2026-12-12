# Chrome Web Store listing

Copy these into the Chrome Web Store developer dashboard.

## Package

`build/hushbud-extension.zip` (made by `bash build.sh`, or downloaded from the GitHub Actions "hushbud-extension" artifact). It has no `key` field; the store assigns the extension ID.

## Name

The store takes the name and summary from `extension/manifest.json`: **Hushbud: Mute Google Meet with AirPods**. The keywords in the name are what the store search matches first.

## Store listing tab

- **Category:** Productivity (Communication, if offered)
- **Language:** English
- **Icon:** `extension/icons/icon128.png`
- **Screenshot (1280×800):** `store/screenshot-1280x800.png`
- **Small promo tile (440×280):** `store/promo-440x280.png`
- **Homepage URL:** https://github.com/agustin-blanc/hushbud
- **Support URL:** https://github.com/agustin-blanc/hushbud/issues

**Summary** (max. 132 characters):

> Mute and unmute Google Meet on your Mac by pressing your AirPods stem, like on iPhone. Needs the free Hushbud Mac app.

**Description:**

> Press your AirPods stem to mute or unmute yourself in Google Meet on a Mac, just like on iPhone.
>
> On macOS, pressing the AirPods stem doesn't control Google Meet. Hushbud fixes that. This extension works together with the free, open-source Hushbud Mac app:
>
> • The Mac app notices the AirPods press during a Meet call.
> • The extension presses Meet's own microphone button, so Meet always shows your real state. Your windows don't move.
> • A short sound confirms whether you're muted or unmuted.
>
> Requirements
> • macOS 14 or later, with an administrator account
> • Google Chrome
> • AirPods with stem press (AirPods 3rd generation and later, AirPods Pro, AirPods Max)
> • The Hushbud Mac app: https://github.com/agustin-blanc/hushbud
>
> Privacy
> No data leaves your Mac. The extension only runs on meet.google.com and only tells the local Hushbud app whether a call is on and whether you're muted. No analytics, no network requests.
>
> Not affiliated with, endorsed by, or sponsored by Google or Apple. Google Meet and Google Chrome are trademarks of Google LLC. AirPods is a trademark of Apple Inc.

## Privacy practices tab

**Single purpose:**

> Toggle the Google Meet microphone when the user presses their AirPods stem, using the companion Hushbud Mac app.

**Permission justifications:**

- **nativeMessaging:** Connects to the Hushbud app installed on the user's Mac. The app detects the AirPods press and asks the extension to toggle Meet's microphone. The only data exchanged is whether a Meet call is on and whether the microphone is muted.
- **scripting:** Injects the extension's content script into Google Meet tabs that were already open when the extension was installed or updated, so they work without reloading the page.
- **Host permission (https://meet.google.com/\*):** Needed to find and click Google Meet's microphone button and to read whether it is muted.

**Remote code:** No, I am not using remote code.

**Data usage:** Collects none of the listed data types. Check the three certifications (no selling or transferring data to third parties, no use for unrelated purposes, no use for creditworthiness or lending).

**Privacy policy URL:** https://github.com/agustin-blanc/hushbud/blob/main/PRIVACY.md

## After approval

The store assigns its own extension ID. Add it to `NativeHostManifest` in `Sources/Install.swift` (allowed_origins) and release a new app version, so the store extension can connect.
