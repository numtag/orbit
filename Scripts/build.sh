#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
  echo 'Orbit requires native Apple Silicon macOS with full Xcode and CMake.' >&2
  exit 1
fi
arch=$(uname -m)
cef=$(Scripts/cef.sh)
cmake -S . -B build -G Xcode -DORBIT_SCREENSHOTS="${ORBIT_SCREENSHOTS:-OFF}" -DCEF_ROOT="$cef" -DPROJECT_ARCH="$arch" -DCMAKE_OSX_ARCHITECTURES="$arch"
cmake --build build --config Release --target Orbit --parallel "${JOBS:-2}"
codesign --verify --deep --strict --verbose build/Release/Orbit.app
