#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin="$(swift build -c release --show-bin-path)"
output="${OUTPUT_DIR:-$PWD/dist}"
app="$output/胡桃日历.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "$bin/WalnutCalendar" "$contents/MacOS/"
ditto "$bin/WalnutCalendar_WalnutCalendar.bundle" "$contents/Resources/WalnutCalendar_WalnutCalendar.bundle"
cp scripts/Info.plist "$contents/Info.plist"
swift scripts/Icon.swift
iconutil -c icns .build/AppIcon.iconset -o "$contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$output/胡桃日历.zip"
