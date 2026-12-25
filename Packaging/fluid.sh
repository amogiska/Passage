#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
revision=e2097ea7cca9e1457c927d16e3aea97053f0e3b0
src="${FLUID_AUDIO_SOURCE:?Set FLUID_AUDIO_SOURCE to the pinned FluidAudio checkout. See docs/Guide.md}"
out="$PWD/build/Fluid"
if [[ ! -d "$src/Sources/FluidAudio" ]] || [[ "$(git -C "$src" rev-parse HEAD)" != "$revision" ]]; then
    echo "Provide FluidAudio $revision via FLUID_AUDIO_SOURCE. See README.md." >&2
    exit 1
fi
mkdir -p "$out" build/cache
if [[ ! -f "$out/libFluidAudio.a" || ! -f "$out/FluidAudio.swiftmodule" || "$0" -nt "$out/libFluidAudio.a" ]]; then
    sourceFiles=()
    while IFS= read -r -d '' f; do sourceFiles+=("$f"); done < <(find "$src/Sources/FluidAudio" -type f -name '*.swift' ! -path '*/TTS/LuxTts/*' -print0)
    xcrun clang -mmacosx-version-min=14.0 -c "$src/Sources/MachTaskSelfWrapper/MachTaskSelf.c" -o "$out/mach.o"
    xcrun swiftc -swift-version 6 -target arm64-apple-macos14.0 -module-cache-path build/cache \
      -I "$src/Sources/MachTaskSelfWrapper/include" -package-name FluidAudio -parse-as-library -module-name FluidAudio -D TTS \
      -whole-module-optimization -Osize -emit-module -emit-module-path "$out/FluidAudio.swiftmodule" \
      -emit-library -static -o "$out/libFluidAudio.a" "${sourceFiles[@]}"
fi
