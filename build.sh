#!/bin/sh
set -eu
cd "$(dirname "$0")"

app="$HOME/Applications/DraftClicker.app"
if [ -e "$app" ]; then
    echo "Refusing to overwrite $app" >&2
    exit 1
fi
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
swiftc -O DraftClicker.swift -o "$app/Contents/MacOS/DraftClicker"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
