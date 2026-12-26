#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
  echo 'Use a native arm64 terminal on an Apple Silicon Mac.' >&2
  exit 1
fi

configuration=Release
if [[ ${1:-} == --debug ]]; then configuration=Debug; fi
python3 Scripts/check_macos.py sdk
cef=$(Scripts/cef.sh)
cmake -S . -B build -G Xcode -DORBIT_SCREENSHOTS="${ORBIT_SCREENSHOTS:-OFF}" \
  -DCEF_ROOT="$cef" -DCMAKE_OSX_SYSROOT="$(xcrun --sdk macosx --show-sdk-path)"
cmake --build build --config "$configuration" --target Orbit --parallel "${JOBS:-2}"
codesign --verify --deep --strict --verbose "build/$configuration/Orbit.app"
python3 Scripts/check_macos.py bundle --configuration "$configuration"
