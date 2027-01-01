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
    <title>胡桃日历 / Walnut Calendar</title>
    <sparkle:bundleIdentifier>$bundle</sparkle:bundleIdentifier>
    <language>en</language>
    <item>
      <title>${version} (${build})</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <description xml:lang="en">For Macs with Apple silicon. This community build is ad hoc signed and has not been notarized by Apple. macOS may ask you to allow calendar access again after updating.</description>
      <description xml:lang="zh-Hans">适用于 Apple 芯片 Mac。社区版使用临时签名，未经 Apple 公证。更新后 macOS 可能要求重新授权日历。</description>
      <description xml:lang="zh-Hant">適用於配備 Apple 晶片的 Mac。社群版使用臨時簽章，未經 Apple 公證。更新後，macOS 可能會要求你重新授權取用行事曆。</description>
      <description xml:lang="ja">Appleシリコン搭載Mac用です。コミュニティ版はアドホック署名を使用しており、Appleの公証を受けていません。更新後にカレンダーへのアクセス許可を再度求められる場合があります。</description>
      <description xml:lang="ko">Apple Silicon이 탑재된 Mac용입니다. 커뮤니티 버전은 임시 서명을 사용하며 Apple의 공증을 받지 않았습니다. 업데이트 후 캘린더 접근 권한을 다시 요청할 수 있습니다.</description>
      <description xml:lang="th">สำหรับ Mac ที่ใช้ Apple Silicon รุ่นชุมชนใช้ลายเซ็นชั่วคราวและไม่ได้รับการรับรองจาก Apple หลังอัปเดต macOS อาจขอสิทธิ์เข้าถึงปฏิทินอีกครั้ง</description>
      <description xml:lang="fr">Pour les Mac avec puce Apple. Cette version communautaire utilise une signature ad hoc et n’a pas été notariée par Apple. Après la mise à jour, macOS peut redemander l’accès aux calendriers.</description>
      <description xml:lang="de">Für Macs mit Apple-Chip. Diese Community-Version ist ad hoc signiert und nicht von Apple notarisiert. Nach dem Update fragt macOS eventuell erneut nach dem Kalenderzugriff.</description>
      <description xml:lang="es">Para Mac con chip de Apple. Esta versión de la comunidad tiene una firma ad hoc y no ha sido certificada por Apple. Tras la actualización, macOS podría volver a solicitar acceso a los calendarios.</description>
      <description xml:lang="pt">Para Mac com chip da Apple. Esta versão da comunidade tem uma assinatura ad hoc e não foi autenticada pela Apple. Após a atualização, o macOS pode voltar a pedir acesso aos calendários.</description>
      <description xml:lang="it">Per Mac con chip Apple. Questa versione della community ha una firma ad hoc e non è stata autenticata da Apple. Dopo l’aggiornamento, macOS potrebbe chiedere di nuovo l’accesso ai calendari.</description>
      <enclosure url="$url" length="$(stat -f %z "$archive")" type="application/octet-stream" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
sign "$feed"
sign --verify "$feed"
