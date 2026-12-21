#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -module-cache-path build/ModuleCache Orbit/Address.swift Tests/main.swift -o build/address-tests
build/address-tests
