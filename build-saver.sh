#!/bin/sh
set -eu
cd "$(dirname "$0")"

app="$HOME/Applications/TikTok Draft Saver.app"
if [ -e "$app" ]; then
    echo "Refusing to overwrite $app" >&2
    exit 1
fi
mkdir -p "$app/Contents/MacOS"
cp DraftSaver-Info.plist "$app/Contents/Info.plist"
swiftc -O -target arm64-apple-macos15.0 ScreenRecognition.swift DraftDuration.swift DraftGrid.swift TrimIcon.swift DraftNavigation.swift \
    DraftRecording.swift DraftExport.swift DraftSaver.swift -o "$app/Contents/MacOS/DraftSaver"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
