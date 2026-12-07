#!/bin/sh
set -eu
cd "$(dirname "$0")"

app="$HOME/Applications/Draft Saver Recording Test.app"
if [ -e "$app" ]; then
    echo "Refusing to overwrite $app" >&2
    exit 1
fi
mkdir -p "$app/Contents/MacOS"
cp RecorderTest-Info.plist "$app/Contents/Info.plist"
swiftc -O RecorderTest.swift -o "$app/Contents/MacOS/RecorderTest"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
