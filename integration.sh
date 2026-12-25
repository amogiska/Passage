#!/bin/bash
# Offline only. No model acquisition, permission requests or system installation.
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in
  "") engines=(qwen) ;;
  --kokoro) engines=(kokoro) ;;
  --all) engines=(kokoro fish breeze qwen) ;;
  *) echo 'Usage: bash integration.sh [--all|--kokoro]' >&2; exit 2 ;;
esac
bash build.sh --tests
bash test.sh --engines
bash test.sh --reopen
bash test.sh --reopen --verify-reopen
bash Checks/director.sh --live --cast
swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path build/cache -parse-as-library Reader.swift Cast.swift CastStore.swift Inference.swift Protocol.swift Plan.swift Advisor.swift Checks/Attribution.swift -o build/attribution-check
swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path build/cache -D RESUME_STANDALONE -parse-as-library Reader.swift Cast.swift CastStore.swift Inference.swift Protocol.swift Plan.swift Advisor.swift Checks/ResumeCases.swift -o build/resume-tests
build/resume-tests
folder=$(mktemp -d build/attribution.XXXX)
build/attribution-check "$folder"
build/attribution-check "$folder" --verify
if [[ "${1:-}" == --all ]]; then
    python="${PASSAGE_VENV:-$HOME/Library/Application Support/Passage/Runtime/venv}/bin/python"
    "$python" -I -B Checks/Fish.py
    "$python" -I -B Checks/Breeze.py
fi
for engine in "${engines[@]}"; do
    echo "Testing $engine"
    bash test.sh --speech-backend "$engine" --resume-play
    bash test.sh --speech-backend "$engine" --file-play
    if [[ "$engine" == "${engines[0]}" ]]; then bash test.sh --buffer "build/$engine-first-1.wav"; fi
    bash test.sh --speech-backend "$engine" --file-play --verify-file
    if [[ "$engine" != fish ]]; then
        bash test.sh --speech-backend "$engine" --jake
        bash test.sh --speech-backend "$engine" --jake --verify-jake
    fi
    bash test.sh --speech-backend "$engine" --speed
done
bash test.sh --speech-backend "${engines[0]}" --automatic --scene --continuity --auto-play
echo "PASS integration: ${engines[*]}"
