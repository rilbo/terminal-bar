<img src="assets/icon.svg" width="64" height="64" alt="">

# Terminal BAR Macos

Created in [T3 Code](https://t3.codes).

App de barre des menus macOS qui liste toutes les sessions terminal ouvertes (Terminal, iTerm, Warp, Ghostty, VS Code, T3 Code…) avec la commande en cours, le dossier, les ports en écoute et des actions rapides (Ctrl-C, kill, Finder, afficher le terminal).

## Build

```sh
./scripts/build-app.sh
cp -R build/TerminalBar.app /Applications/ && open /Applications/TerminalBar.app
```

Requiert macOS 13+ et les Command Line Tools (Swift).
