#!/bin/sh
# Install the latest Terminal Bar release into /Applications.
# Usage: curl -fsSL https://raw.githubusercontent.com/rilbo/terminal-bar/main/scripts/install.sh | sh
set -eu

URL="https://github.com/rilbo/terminal-bar/releases/latest/download/TerminalBar.zip"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading Terminal Bar..."
curl -fsSL "$URL" -o "$TMP/TerminalBar.zip"
ditto -x -k "$TMP/TerminalBar.zip" "$TMP"

# Quit a running copy before replacing it.
osascript -e 'quit app "TerminalBar"' >/dev/null 2>&1 || true

rm -rf /Applications/TerminalBar.app
ditto "$TMP/TerminalBar.app" /Applications/TerminalBar.app
# The app is not notarized: drop the quarantine flag so Gatekeeper lets it open.
xattr -dr com.apple.quarantine /Applications/TerminalBar.app 2>/dev/null || true

open /Applications/TerminalBar.app
echo "Installed /Applications/TerminalBar.app. Look for it in the menu bar."
