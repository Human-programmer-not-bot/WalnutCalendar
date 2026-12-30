#!/bin/bash
# Run after package.sh, from the repository root. Only sign a verified release archive.
set -euo pipefail
key=${SPARKLE_PRIVATE_KEY:-}
unset SPARKLE_PRIVATE_KEY
if [[ -z "$key" && "${GITHUB_ACTIONS:-}" == true ]]; then
    echo "Missing SPARKLE_PRIVATE_KEY. Refusing to publish an unsigned update." >&2
    exit 1
fi
archive=${1:?Expected path to the verified ZIP}
app=${2:?Expected path to the app extracted from the ZIP}
tag=${3:?Expected release tag}
plist="$app/Contents/Info.plist"
tools=(.build/artifacts/*/Sparkle/bin/sign_update)
[[ ${#tools[@]} == 1 && -x "${tools[0]}" ]]

sign() {
    if [[ -n "$key" ]]; then
        printf '%s\n' "$key" | "${tools[0]}" --ed-key-file - "$@"
    else
        "${tools[0]}" --account local.walnut.calendar "$@"
    fi
}

read_value() { plutil -extract "$1" raw -o - "$plist"; }
version=$(read_value CFBundleShortVersionString)
build=$(read_value CFBundleVersion)
minimum=$(read_value LSMinimumSystemVersion)
bundle=$(read_value CFBundleIdentifier)
[[ "$bundle" == local.walnut.calendar && "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]]
[[ "$build" =~ ^[1-9][0-9]*$ && "$minimum" =~ ^[0-9]+(\.[0-9]+)*$ ]]
[[ "$tag" == "v$version-build.${tag##*.}" && "${tag##*.}" =~ ^[0-9]+$ ]]
codesign --verify --deep --strict "$app"
signature=$(sign -p "$archive")
# Check against the public key shipped to users, not just the CI signing key.
swift - "$archive" "$(read_value SUPublicEDKey)" "$signature" <<'SWIFT'
import Foundation
import CryptoKit
let args = CommandLine.arguments
let data = try Data(contentsOf: URL(fileURLWithPath: args[1]))
guard let publicKey = Data(base64Encoded: args[2]),
      let signature = Data(base64Encoded: args[3]),
      try Curve25519.Signing.PublicKey(rawRepresentation: publicKey).isValidSignature(signature, for: data)
else {
    FileHandle.standardError.write(Data("Signature does not match the bundled Sparkle public key.\n".utf8))
    exit(1)
}
SWIFT

feed="$(dirname "$archive")/appcast.xml"
url="https://github.com/Human-programmer-not-bot/WalnutCalendar/releases/download/$tag/WalnutCalendar-macOS-arm64.zip"
cat > "$feed" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>胡桃日历</title>
    <sparkle:bundleIdentifier>$bundle</sparkle:bundleIdentifier>
    <language>zh-CN</language>
    <item>
      <title>胡桃日历 ${version}（构建 ${build}）</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <description>适用于 Apple 芯片 Mac。社区版使用临时签名，未经 Apple 公证。更新后 macOS 可能要求重新授权日历。</description>
      <enclosure url="$url" length="$(stat -f %z "$archive")" type="application/octet-stream" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
sign "$feed"
sign --verify "$feed"
