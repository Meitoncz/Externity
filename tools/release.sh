#!/bin/sh
# Builds the signed and notarized disk image of a release.
#   sh tools/release.sh 1.0.0    output: build/release/Externity-1.0.0.dmg
# Needs a "Developer ID Application" certificate in the keychain, dmgbuild (`pip install dmgbuild`, or
# DMGBUILD=/path/to/dmgbuild) and notarytool credentials stored under the profile in NOTARY_PROFILE
# (`xcrun notarytool store-credentials`).
set -eu
cd "$(dirname "$0")/.."

version=${1:?usage: sh tools/release.sh <version>}
profile=${NOTARY_PROFILE:-DELOS-notary}
identity="Developer ID Application"
out=build/release
app="$out/derived/Build/Products/Release/Externity.app"
dmg="$out/Externity-$version.dmg"

rm -rf "$out"
mkdir -p "$out"

swift test
xcodebuild -quiet -project Externity.xcodeproj -scheme Externity -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$out/derived" \
    MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)" \
    CODE_SIGN_IDENTITY="$identity" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO OTHER_CODE_SIGN_FLAGS=--timestamp build
codesign --verify --strict --deep "$app"

"${DMGBUILD:-dmgbuild}" -s tools/dmg/settings.py -D app="$app" "Externity $version" "$dmg"
codesign --sign "$identity" --timestamp "$dmg"
xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature --verbose "$dmg"
echo "$dmg"
