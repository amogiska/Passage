#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/cache
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path build/cache -parse-as-library \
  Reader.swift Cast.swift Inference.swift Advisor.swift CastStore.swift Protocol.swift Plan.swift Director.swift \
  Cases.swift Backends/KokoroCast.swift Checks/DirectorTest.swift -o build/director-test
build/director-test "$@"
