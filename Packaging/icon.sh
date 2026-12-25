#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Assets build/cache build/Passage.iconset
swift -module-cache-path build/cache Packaging/Icon.swift
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [[ $scale = 2 ]]; then suffix="@2x"; fi
        px=$((size*scale))
        sips -z "$px" "$px" Assets/Passage.png --out "build/Passage.iconset/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
iconutil -c icns build/Passage.iconset -o Assets/Passage.icns
