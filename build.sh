#!/bin/bash
# Builds build/Claudes.app; "./build.sh install" also copies it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP=build/Claudes.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Claudes "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
echo "Kész: $APP"

if [ "${1:-}" = "install" ]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/Claudes.app"
    cp -R "$APP" "$HOME/Applications/"
    echo "Telepítve: $HOME/Applications/Claudes.app"
fi
