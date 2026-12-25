#!/bin/zsh
# Builds StickyNotesMCP.app for other people's Macs: signed with a Developer ID, checked by Apple, and zipped.
#   scripts/release.sh --identity "Developer ID Application: Name (TEAMID)" --profile <notarytool profile>
# docs/DISTRIBUTION.md says how to get both. The password stays in the keychain, and nothing is published.
set -euo pipefail
cd "${0:A:h}/.."

stop() { print -u2 -r -- "$1"; exit 1; }

usage='Usage: scripts/release.sh --identity "Developer ID Application: Name (TEAMID)" --profile <notarytool profile>'
identity= profile=
while (( $# )); do
  case "$1" in
    --identity) identity=${2:-}; shift $(( $# > 1 ? 2 : 1 )) ;;
    --profile) profile=${2:-}; shift $(( $# > 1 ? 2 : 1 )) ;;
    *) stop "Unknown option: $1
$usage" ;;
  esac
done
[[ -n "$identity" ]] || stop "The signing identity is missing. See docs/DISTRIBUTION.md.
$usage"
[[ -n "$profile" ]] || stop "The notarytool profile is missing. See docs/DISTRIBUTION.md.
$usage"

# Only a Developer ID Application certificate will do. Apple refuses to notarize what the others sign.
# Its fingerprint is used from here on, because two certificates can have the same name.
fingerprint=
identities=$(security find-identity -v -p codesigning)
while read -r _ hash name; do
  name=${${name#\"}%\"*}
  if [[ "$name" == "Developer ID Application: "* && ( "$name" == "$identity" || "$hash" == "$identity" ) ]]; then
    fingerprint=$hash
    break
  fi
done <<< "$identities"
[[ -n "$fingerprint" ]] || stop "The keychain has no valid Developer ID Application certificate called \"$identity\".
See the ones it has with: security find-identity -v -p codesigning
docs/DISTRIBUTION.md says how to make one."

# Asks Apple for the earlier submissions, which works only if the profile exists and its password is still good.
if ! answer=$(xcrun notarytool history --keychain-profile "$profile" 2>&1); then
  stop "The notarytool profile \"$profile\" does not work:
$answer
docs/DISTRIBUTION.md says how to make one."
fi

scripts/build-app.sh
app=.build/StickyNotesMCP.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
id=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
zip=StickyNotesMCP-$version.zip
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
rm -f ".build/$zip" ".build/$zip.sha256"

# The helper first, because the signature of the app covers it. Neither needs an entitlement: see docs/DISTRIBUTION.md.
codesign --force --options runtime --timestamp --identifier "$id.helper" --sign "$fingerprint" "$app/Contents/Helpers/sticky-notes"
codesign --force --options runtime --timestamp --sign "$fingerprint" "$app"
codesign --verify --deep --strict "$app"

echo "Sending the app to Apple. This usually takes a few minutes."
ditto -c -k --keepParent "$app" "$work/$zip"
# A refused app is read from the answer, because notarytool does not always fail for it.
xcrun notarytool submit "$work/$zip" --keychain-profile "$profile" --wait --output-format plist > "$work/answer.plist" ||
  stop "Apple did not check the app:
$(cat "$work/answer.plist")"
result=$(plutil -extract status raw "$work/answer.plist")
if [[ "$result" != Accepted ]]; then
  stop "Apple's answer is \"$result\". Read why with:
xcrun notarytool log $(plutil -extract id raw "$work/answer.plist") --keychain-profile \"$profile\""
fi

xcrun stapler staple "$app"
xcrun stapler validate "$app"
# The same check a Mac does before it opens a downloaded app.
spctl --assess --type execute --verbose "$app"

# Zipped again, because the ticket from Apple is now inside the app.
ditto -c -k --keepParent "$app" ".build/$zip"
(cd .build && shasum -a 256 "$zip" > "$zip.sha256")
echo "Made .build/$zip"
cat ".build/$zip.sha256"
