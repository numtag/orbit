#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 6 -module-cache-path build/ModuleCache Orbit/Address.swift Orbit/Library.swift Orbit/Commands.swift Orbit/EngineVersion.swift Tests/main.swift -o build/address-tests
build/address-tests
python3 Tests/import_legacy.py
python3 -B Tests/cef.py
python3 -B Tests/signing.py
if [[ ${1:-} == --appkit ]]; then
  swiftc -typecheck -whole-module-optimization -swift-version 6 -D ORBIT_SCREENSHOTS -module-cache-path build/ModuleCache \
    -import-objc-header Engine/OrbitEngine.h Orbit/*.swift Tests/WindowCapture.swift Tests/BrowserSmoke.swift
  swiftc -swift-version 6 -module-cache-path build/ModuleCache Orbit/Commands.swift Orbit/Address.swift Orbit/Library.swift Tests/AppKit.swift -o build/appkit-tests
  build/appkit-tests
fi
