#!/bin/bash
# No network or downloads. Each temporary home sees just one local checkpoint.
set -euo pipefail
cd "$(dirname "$0")/.."
installer="${1:-build/Install Passage.app}"
codesign --verify --deep --strict "$installer"
mkdir -p build/cache
sources=()
for path in Packaging/*.swift; do
    if [[ "$path" != Packaging/Icon.swift ]]; then sources+=("$path"); fi
done
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path build/cache -parse-as-library \
    -D INSTALLER_CHECK "${sources[@]}" Checks/SelectedInstaller.swift -o build/check-selected-installer
fixtures=("${PASSAGE_VENV:-$PWD/.trial/venv}" "${PASSAGE_KOKORO:-$PWD/build/LocalKokoro}"
          "${PASSAGE_QWEN:-$PWD/.trial/model}" "${PASSAGE_BREEZE:-$PWD/../breeze-trial/model}"
          "${PASSAGE_FISH:-$PWD/../drama3-trial/model}")
unset PASSAGE_KOKORO PASSAGE_QWEN PASSAGE_FISH PASSAGE_BREEZE PASSAGE_VENV PASSAGE_CHECK_RUNTIME
build/check-selected-installer "$installer" "${fixtures[@]}"
