# Contributing to Hushbud

Thanks for helping. Bug reports, ideas and pull requests are all welcome here, so a fix can reach everyone who uses Hushbud.

## Ways to help

- **Found a bug?** [Open a bug report](https://github.com/agustin-blanc/hushbud/issues/new?template=bug_report.yml).
- **Have an idea or a question?** Start a thread in [Discussions](https://github.com/agustin-blanc/hushbud/discussions).
- **Want to write code?** Look for issues labeled [`good first issue`](https://github.com/agustin-blanc/hushbud/labels/good%20first%20issue) or [`help wanted`](https://github.com/agustin-blanc/hushbud/labels/help%20wanted). For anything bigger than a small fix, comment on the issue first so we agree on the approach before you spend time on it.

## Build and test

You need a Mac with macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/agustin-blanc/hushbud.git
cd hushbud
bash build.sh
build/Hushbud.app/Contents/MacOS/Hushbud --selftest
```

To try your build with Chrome:

1. Quit any running Hushbud and open `build/Hushbud.app`.
2. In `chrome://extensions`, turn on Developer mode and load the `extension` folder with **Load unpacked**.
3. Tell your build to accept that unpacked extension (its ID is shown on its card):
   ```sh
   defaults write io.github.agustin-blanc.hushbud DevExtensionIDs -array <extension-id>
   ```
4. Restart the app and join a Google Meet call.

[AGENTS.md](AGENTS.md) explains how the pieces fit together, file by file.

## Pull requests

- Keep each pull request to one change, and explain what it fixes and how you tested it.
- Run `--selftest` before you push. CI builds the app and runs it on every pull request.
- Code, comments, docs and commit messages are in English.
- Add a line under **Unreleased** in [CHANGELOG.md](CHANGELOG.md) for anything a user would notice.
- No new dependencies: Hushbud uses only what ships with macOS and Chrome.

By contributing, you agree that your work is released under the [MIT License](LICENSE).
