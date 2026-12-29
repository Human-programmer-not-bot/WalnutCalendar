#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
identity="${CODE_SIGN_IDENTITY:-$(git config --local --get walnutcalendar.signingIdentity 2>/dev/null || true)}"
if [[ -z "$identity" && -d "/Applications/胡桃日历.app" ]]; then
    echo "已安装胡桃日历，请指定 CODE_SIGN_IDENTITY 或配置 walnutcalendar.signingIdentity，避免意外改用临时签名。" >&2
    exit 1
fi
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
codesign --force --sign "${identity:--}" "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$output/胡桃日历.zip"
