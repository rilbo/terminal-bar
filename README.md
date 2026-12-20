<img src="assets/icon.svg" width="64" height="64" alt="">

# Terminal Bar

A macOS menu bar app that lists every open terminal session (Terminal, iTerm, Warp, Ghostty, VS Code, T3 Code…) with its running command, folder and listening ports, plus quick actions: Ctrl-C, kill, reveal in Finder, show the terminal. It also shows background dev servers that have no terminal.

*Application de barre des menus macOS qui liste toutes les sessions terminal ouvertes avec la commande en cours, le dossier, les ports en écoute et des actions rapides.*

<p align="center"><img src="assets/demo.gif" width="800" alt="Terminal Bar: open the panel from the menu bar, expand a session's process tree, stop a dev server"></p>

<p align="center"><a href="assets/terminal-bar-demo.mp4">▶︎ Watch the 27-second demo video</a></p>

## Install

Requires macOS 13 or later (Apple Silicon or Intel). Available in English and French.

```sh
curl -fsSL https://raw.githubusercontent.com/rilbo/terminal-bar/main/scripts/install.sh | sh
```

This downloads the latest release into `/Applications` and opens it. Run the same command again to update.

**Manual install:** download `TerminalBar.zip` from the [latest release](https://github.com/rilbo/terminal-bar/releases/latest), unzip it and move `TerminalBar.app` to `/Applications`. The app is not notarized yet, so macOS blocks the first launch. Run this once to allow it:

```sh
xattr -dr com.apple.quarantine /Applications/TerminalBar.app
```

## Build from source

Requires Xcode or the Command Line Tools.

```sh
./scripts/build-app.sh
cp -R build/TerminalBar.app /Applications/ && open /Applications/TerminalBar.app
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Issues and pull requests are welcome, in English or French.

## License

[MIT](LICENSE)

Created in [T3 Code](https://t3.codes).
