#!/bin/sh
set -eu
cd "$(dirname "$0")"

app="$HOME/Applications/Draft Saver Navigation Test.app"
if [ -e "$app" ]; then
    echo "Refusing to overwrite $app" >&2
    exit 1
fi
mkdir -p "$app/Contents/MacOS"
cp NavigationTest-Info.plist "$app/Contents/Info.plist"
swiftc -O ScreenRecognition.swift DraftDuration.swift DraftGrid.swift TrimIcon.swift DraftNavigation.swift NavigationTest.swift \
    -o "$app/Contents/MacOS/NavigationTest"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
