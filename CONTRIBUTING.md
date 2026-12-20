# Contributing

Thanks for helping. Issues and pull requests are welcome, in English or French.

## Build and run

Requires macOS 13+ and Xcode (or the Command Line Tools).

```sh
./scripts/build-app.sh
open build/TerminalBar.app
```

The code lives in `Sources/TerminalBar`:

- `ProcessScanner.swift` finds terminal sessions, their commands, folders and listening ports.
- `Snapshot.swift` holds the data model.
- `StatusBarController.swift` and `SessionPanel.swift` draw the menu bar item and panel.

## Pull requests

1. Keep each PR to one change.
2. Make sure `./scripts/build-app.sh` builds without errors (CI runs it too).
3. For UI changes, add a screenshot in light and dark mode.

## Good first contributions

- Support for another terminal app.
- Better detection of dev servers and their ports.
- Translations (see below).

## Translations

The UI is written in English in the code. Each other language is a `Localizable.strings` file in `Resources/<lang>.lproj/`, keyed by the English text. To add one:

1. Copy `Resources/fr.lproj` to `Resources/<lang>.lproj` (for example `de.lproj`).
2. Translate the right-hand side of each line. Keep `%@` and `%lld` placeholders.
3. Build, then check it with `build/TerminalBar.app/Contents/MacOS/TerminalBar --snapshot /tmp/shots -AppleLanguages '(<lang>)'`.

## Releases

Maintainers push a tag such as `v1.2.0`. GitHub Actions builds a universal app and publishes the release.

## Demo media

The README GIF and demo video are rendered from real panel images. See [marketing/README.md](marketing/README.md) to regenerate them after a UI change.
