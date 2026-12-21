#!/bin/bash
# Test-only bundle for a CI image whose SDK is newer than the host OS.
set -euo pipefail
cd "$(dirname "$0")/.."
cmake -S . -B build/UITests -G Xcode -DORBIT_TEST_HOST=ON -DORBIT_SCREENSHOTS=ON \
  -DCEF_ROOT="$(Scripts/cef.sh)" -DCMAKE_OSX_SYSROOT="$(xcrun --sdk macosx --show-sdk-path)"
cmake --build build/UITests --config Release --target Orbit --parallel 3
codesign --verify --deep --strict build/UITests/Release/Orbit.app
