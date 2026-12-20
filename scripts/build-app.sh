#!/bin/sh
# Build TerminalBar.app into ./build (release, universal arm64 + x86_64, ad-hoc signed).
# Optional: VERSION=1.2.3 ./scripts/build-app.sh  stamps the version into Info.plist.
# Optional: ZIP=1 also writes build/TerminalBar.zip (what the GitHub release ships).
set -eu
cd "$(dirname "$0")/.."

ARCHS="--arch arm64 --arch x86_64"
# shellcheck disable=SC2086
swift build -c release $ARCHS
# shellcheck disable=SC2086
BIN="$(swift build -c release $ARCHS --show-bin-path)/TerminalBar"
APP="build/TerminalBar.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/TerminalBar"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi

codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

if [ -n "${ZIP:-}" ]; then
    rm -f build/TerminalBar.zip
    ditto -c -k --keepParent "$APP" build/TerminalBar.zip
    echo "Zipped build/TerminalBar.zip"
fi

echo "Install: cp -R $APP /Applications/ && open /Applications/TerminalBar.app"
