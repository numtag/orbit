#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 6 -module-cache-path build/ModuleCache Orbit/Address.swift Orbit/Library.swift Tests/main.swift -o build/address-tests
build/address-tests
if [[ ${1:-} == --appkit ]]; then
  swiftc -swift-version 6 -module-cache-path build/ModuleCache Orbit/Design.swift Tests/AppKit.swift -o build/appkit-tests
  build/appkit-tests
fi
