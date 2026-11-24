#!/bin/sh
# Build TerminalBar.app into ./build (release, ad-hoc signed).
set -eu
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/TerminalBar"
APP="build/TerminalBar.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/TerminalBar"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null

echo "Built $APP"
echo "Install: cp -R $APP /Applications/ && open /Applications/TerminalBar.app"
