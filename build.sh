#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -m) == arm64 ]] || { echo 'Build on an Apple Silicon Mac.' >&2; exit 1; }
out=build
flags=(-O)
case "${1:-}" in
  --tests) out=build/Tests; flags=(-D PASSAGE_TESTS Cases.swift Checks/Automatic.swift Checks/Playback.swift Checks/Buffer.swift Checks/LongBook.swift Checks/Reopen.swift Tests.swift) ;;
  "") ;;
  *) echo 'Usage: bash build.sh [--tests]' >&2; exit 2 ;;
esac
mkdir -p "$out" build/cache
bash Packaging/fluid.sh
fluid="${FLUID_AUDIO_SOURCE:?Set FLUID_AUDIO_SOURCE to the pinned FluidAudio checkout. See docs/Guide.md}"
stage=$(mktemp -d "$out/stage.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
app="$stage/Passage.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
plutil -lint Info.plist
cp Info.plist "$app/"
cp Assets/Passage.icns Qwen.py fish_worker.py breeze_worker.py speech_pcm.py Fixtures/dialogue.txt "$app/Resources/"
mkdir -p "$app/Helpers" "$app/Resources/Licenses"
cp "$fluid/LICENSE" "$app/Resources/Licenses/FluidAudio-LICENSE"
cp -R "$fluid/ThirdPartyLicenses" "$app/Resources/Licenses/"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path build/cache -parse-as-library \
  -I build/Fluid -I "$fluid/Sources/MachTaskSelfWrapper/include" Protocol.swift Backends/KokoroCast.swift KokoroVoice.swift \
  build/Fluid/mach.o -L build/Fluid -lFluidAudio -Xlinker -dead_strip -o "$app/Helpers/KokoroVoice"
codesign -fs - "$app/Helpers/KokoroVoice"
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -O2 -mmacosx-version-min=14.0 -I"$sdk/usr/include/libxml2" -c Import.c -o "$stage/Import.o"
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path build/cache \
    -import-objc-header Import.h -parse-as-library Reader.swift Cast.swift Inference.swift \
    Advisor.swift Director.swift CastStore.swift VoiceRuntime.swift Backends/*.swift Protocol.swift Plan.swift Import.swift \
    Audio.swift SpeechSettings.swift Voices.swift Main.swift "${flags[@]}" "$stage/Import.o" -larchive -lxml2 -o "$app/MacOS/Passage"
codesign --force --sign - "$stage/Passage.app"
codesign --verify --deep --strict "$stage/Passage.app"
if [[ -e "$out/Passage.app" ]]; then
    mv "$out/Passage.app" "$stage/previous.app"
fi
if ! mv "$stage/Passage.app" "$out/Passage.app"; then
    if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$out/Passage.app"; fi
    exit 1
fi
echo "Built $out/Passage.app"
