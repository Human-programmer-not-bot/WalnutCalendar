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
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/Frameworks"
cp "$bin/WalnutCalendar" "$contents/MacOS/"
# SwiftPM uses the lowercased checkout directory as the root package identity.
sparkle=(.build/artifacts/*/Sparkle)
[[ ${#sparkle[@]} == 1 && -f "${sparkle[0]}/LICENSE" ]]
framework="$contents/Frameworks/Sparkle.framework"
ditto "${sparkle[0]}/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$framework"
cp "${sparkle[0]}/LICENSE" "$contents/Resources/Sparkle-LICENSE.txt"
codesign --verify --deep --strict "$framework"
bundle=WalnutCalendar_WalnutCalendar.bundle
target="$contents/Resources/$bundle"
if [[ -d "$bin/$bundle/Contents" ]]; then
    ditto "$bin/$bundle" "$target"
else
    # Native SwiftPM produces a flat directory. Use a macOS bundle in both builds.
    mkdir -p "$target/Contents/Resources"
    ditto "$bin/$bundle" "$target/Contents/Resources"
    plist="$target/Contents/Info.plist"
    plutil -create xml1 "$plist"
    plutil -insert CFBundleIdentifier -string local.walnut.calendar.resources "$plist"
    plutil -insert CFBundleDevelopmentRegion -string en "$plist"
    plutil -insert CFBundlePackageType -string BNDL "$plist"
fi
test -s "$target/Contents/Resources/Walnut.png"
test -s "$target/Contents/Resources/PublicHolidays.json"
test -s "$target/Contents/Resources/Holidays-LICENSE.txt"
# Permission prompts and the app name are read from the main bundle.
for strings in scripts/*.lproj/InfoPlist.strings; do
    language=$(basename "$(dirname "$strings")")
    mkdir -p "$contents/Resources/$language"
    plutil -lint "$strings"
    cp "$strings" "$contents/Resources/$language/"
    test -s "$target/Contents/Resources/$language/Localizable.strings" ||
        test -s "$target/Contents/Resources/$(echo "$language" | tr '[:upper:]' '[:lower:]')/Localizable.strings"
done
cp scripts/Info.plist "$contents/Info.plist"
if [[ -n "${WALNUT_BUILD:-}" ]]; then
    [[ "$WALNUT_BUILD" =~ ^[1-9][0-9]*$ ]]
    plutil -replace CFBundleVersion -string "$WALNUT_BUILD" "$contents/Info.plist"
fi
xcode_major=$(xcodebuild -version 2>/dev/null | awk '/^Xcode / {print int($2)}') || xcode_major=0
if [[ "$xcode_major" -ge 26 ]]; then
    icon="$PWD/.build/AppIcon.icon"
    mkdir -p "$icon/Assets"
    cp scripts/AppIcon.icon/icon.json "$icon/"
    swift scripts/Icon.swift "$icon/Assets/Felt.png"
    xcrun actool "$icon" --compile "$contents/Resources" --app-icon AppIcon \
        --platform macosx --target-device mac --minimum-deployment-target 14.0 \
        --output-partial-info-plist "$PWD/.build/app-icon.plist"
    test -s "$contents/Resources/Assets.car"
    plutil -insert CFBundleIconName -string AppIcon "$contents/Info.plist"
fi
# Keep the complete set of sizes for the running Dock icon and older macOS.
swift scripts/Icon.swift
iconutil -c icns .build/AppIcon.iconset -o "$contents/Resources/AppIcon.icns"
test -s "$contents/Resources/AppIcon.icns"
codesign --force --sign "${identity:--}" "$app"
codesign --verify --deep --strict "$app"
# Reusing dist/ otherwise preserves the old bundle date and stale icon cache.
touch "$app"
ditto -c -k --keepParent "$app" "$output/胡桃日历.zip"
