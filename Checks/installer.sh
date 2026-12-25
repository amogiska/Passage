#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${1:?Pass a local runtime directory, or --approved-network-test only with permission}"
installer="${2:-build/Install Passage.app}"
codesign --verify --deep --strict "$installer"
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path build/cache -parse-as-library \
  -D INSTALLER_CHECK Packaging/{Install,InstallerUI,KokoroAssets,OptionalModels}.swift Checks/Installer.swift -o build/check-installer
build/check-installer "$installer" "$1"
