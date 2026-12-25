#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ${1:-} != --reuse-build ]]; then bash build.sh; fi
codesign --verify --deep --strict build/Passage.app
stage=$(mktemp -d build/wizard.XXXXXXXX)
trap 'rm -rf -- "$stage"' EXIT
app="$stage/Install Passage.app"
mkdir -p "$app/Contents/"{Helpers,MacOS,Resources}
cp Packaging/Installer.plist "$app/Contents/Info.plist"
cp Assets/Passage.icns Packaging/{kokoro.json,optional.json,runtime.py,model.json,requirements.lock} "$app/Contents/Resources/"
ditto --norsrc --noextattr --noacl build/Passage.app "$app/Contents/Helpers/Passage.app"
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path build/cache -parse-as-library \
  Packaging/{Install,InstallerUI,KokoroAssets,OptionalModels}.swift -o "$app/Contents/MacOS/InstallPassage"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ -e "build/Install Passage.app" ]]; then mv "build/Install Passage.app" "$stage/previous.app"; fi
mv "$app" build/
