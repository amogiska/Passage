#!/bin/bash
# Run after --file-play. --all checks all engines, --long also checks the
# long fixture. ASR edits and timing deltas are observations, not ground truth.
set -euo pipefail
cd "$(dirname "$0")/.."
for arg in "$@"; do
    case "$arg" in
        --all|--long) ;;
        *) echo 'Usage: bash Checks/transcribe.sh [--all] [--long]' >&2; exit 2 ;;
    esac
done
mkdir -p build/cache
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path build/cache -parse-as-library \
    Checks/Transcribe.swift -o build/transcribe
build/transcribe "$@"
