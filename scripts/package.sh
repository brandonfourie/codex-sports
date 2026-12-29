#!/bin/bash
set -euo pipefail
edition=$1
[[ "$edition" == Full || "$edition" == Core ]]
ipa="Matchday-$edition-unsigned.ipa"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/Payload"
ditto "build/Build/Products/Release-iphoneos/Matchday-$edition.app" "$tmp/Payload/Matchday-$edition.app"
(cd "$tmp" && zip -qry "$ipa" Payload)
mv "$tmp/$ipa" .
unzip -tq "$ipa"
unzip -q "$ipa" -d "$tmp/readback"
app="$tmp/readback/Payload/Matchday-$edition.app"
validate() {
  local file="$1/Info.plist"
  plutil -lint "$file"
  test "$(plutil -extract CFBundleIdentifier raw "$file")" = "$2"
  test "$(plutil -extract CFBundlePackageType raw "$file")" = "$3"
  test "$(plutil -extract DTPlatformName raw "$file")" = iphoneos
  local exe="$1/$(plutil -extract CFBundleExecutable raw "$file")"
  test -x "$exe"
  lipo "$exe" -verify_arch arm64
  test ! -e "$1/_CodeSignature"
}
id=com.brandonfourie.matchday
validate "$app" "$id" APPL
count=$(find "$app" -name '*.appex' | wc -l)
if [[ "$edition" == Full ]]; then
  test "$count" -eq 1
  widget="$app/PlugIns/MatchdayWidgets.appex"
  validate "$widget" "$id.widgets" 'XPC!'
  test "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw "$widget/Info.plist")" = com.apple.widgetkit-extension
else
  test "$count" -eq 0
fi
shasum -a 256 "$ipa" > "$ipa.sha256"
shasum -a 256 -c "$ipa.sha256"
