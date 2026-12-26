#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build

# Check the complete AppKit side directly, without building CEF or launching Orbit.
typecheck_browser() {
  local target
  target="arm64-apple-macosx$(cat .macos-version)"
  xcodebuild -version
  xcrun --sdk macosx --show-sdk-version
  xcrun --sdk macosx swiftc -typecheck -whole-module-optimization -swift-version 6 \
    -target "$target" -D ORBIT_SCREENSHOTS -module-cache-path build/ModuleCache \
    -import-objc-header Engine/OrbitEngine.h Orbit/*.swift Tests/WindowCapture.swift Tests/BrowserSmoke.swift
}
if [[ ${1:-} == --typecheck ]]; then
  typecheck_browser
  exit 0
fi

swiftc -swift-version 6 -module-cache-path build/ModuleCache Orbit/Address.swift Orbit/Library.swift Orbit/Commands.swift Orbit/EngineVersion.swift Tests/main.swift -o build/address-tests
build/address-tests
python3 Tests/import_legacy.py
python3 -B Tests/cef.py
python3 -B Tests/signing.py
python3 -B Tests/ci_storage.py
python3 -B Tests/maintenance.py
if [[ ${1:-} == --appkit ]]; then
  typecheck_browser
  xcrun swiftc -typecheck -module-cache-path build/ModuleCache Scripts/Trash.swift
  swiftc -swift-version 6 -module-cache-path build/ModuleCache Orbit/Commands.swift Orbit/Address.swift Orbit/Library.swift Tests/AppKit.swift -o build/appkit-tests
  build/appkit-tests
fi
