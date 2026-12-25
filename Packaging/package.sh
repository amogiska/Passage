#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Packaging/installer.sh
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
name="Install-Passage-$version-arm64"
stage=$(mktemp -d build/package.XXXXXXXX)
trap 'rm -rf -- "$stage"' EXIT
installer="build/Install Passage.app"
codesign --verify --deep --strict "$installer"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$installer" "$stage/$name.zip"
mkdir -p dist
mv "$stage/$name.zip" dist/
cd dist
shasum -a 256 "$name.zip" > "$name.zip.sha256"
shasum -a 256 -c "$name.zip.sha256"
