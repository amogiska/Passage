#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
    --local) out=build/local ;;
    --release)
        out=dist
        : "${PASSAGE_SIGN_ID:?Set the SHA-1 fingerprint of a Developer ID Application identity}"
        : "${PASSAGE_NOTARY_PROFILE:?Set the notarytool keychain profile name}"
        if ! security find-identity -v -p codesigning | awk -v id="$PASSAGE_SIGN_ID" '
            $2 == id && /"Developer ID Application: / { found=1 }
            END { exit !found }'; then
            echo 'No matching valid Developer ID Application identity.' >&2
            exit 1
        fi
        xcrun notarytool history --keychain-profile "$PASSAGE_NOTARY_PROFILE" >/dev/null
        ;;
    *) echo "Usage: bash Packaging/package.sh --local | --release" >&2; exit 2 ;;
esac
[[ $# == 1 ]] || exit 2
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
[[ "$version" == "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Packaging/Installer.plist)" ]] || exit 1
name="Install-Passage-$version-arm64"
if [[ $1 == --local ]]; then name="$name-LOCAL-UNNOTARIZED"; fi
bash Packaging/installer.sh
stage=$(mktemp -d build/package.XXXXXXXX)
trap 'rm -rf -- "$stage"' EXIT
mkdir "$stage/$name"
cp LICENSE "$stage/$name/"
installer="$stage/$name/Install Passage.app"
ditto --norsrc --noextattr --noacl "build/Install Passage.app" "$installer"
reader="$installer/Contents/Helpers/Passage.app"

sign() {
    codesign --force --options runtime --timestamp --sign "$PASSAGE_SIGN_ID" "$1"
    codesign --verify --strict "$1"
}
notarize() {
    local app="$1" archive="$stage/$2.zip" result="$stage/$2.json"
    ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "$archive"
    xcrun notarytool submit "$archive" --keychain-profile "$PASSAGE_NOTARY_PROFILE" \
        --wait --timeout 30m --output-format json >"$result" || { cat "$result" >&2; return 1; }
    cat "$result"
    [[ "$(plutil -extract status raw -o - "$result")" == Accepted ]] || return 1
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
}
if [[ $1 == --release ]]; then
    # Setup copies the reader out of the installer. It needs its own ticket.
    sign "$reader/Contents/Helpers/KokoroVoice"
    sign "$reader"
    notarize "$reader" reader
    sign "$installer"
    notarize "$installer" installer
fi
codesign --verify --deep --strict "$installer"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$stage/$name" "$stage/$name.zip"
ditto -x -k "$stage/$name.zip" "$stage/check"
copy="$stage/check/$name/Install Passage.app"
for app in "$copy" "$copy/Contents/Helpers/Passage.app"; do
    codesign --verify --deep --strict "$app"
    if [[ $1 == --release ]]; then
        xcrun stapler validate "$app"
        spctl --assess --type execute --verbose "$app"
        syspolicy_check distribution "$app"
    fi
done
(
    cd "$stage"
    shasum -a 256 "$name.zip" > "$name.zip.sha256"
    shasum -a 256 -c "$name.zip.sha256"
)
mkdir -p "$out"
mv "$stage/$name.zip" "$stage/$name.zip.sha256" "$out/"
echo "Verified $out/$name.zip"
