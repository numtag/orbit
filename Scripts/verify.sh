#!/bin/bash
# Build and exercise the same local application that the user will launch.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
  echo "Use a native arm64 terminal on an Apple Silicon Mac." >&2
  exit 1
fi
if ! xcodebuild -version || ! xcrun --find swiftc; then
  echo "Select full Xcode 27.3 or newer and complete its first-launch setup." >&2
  exit 1
fi
if ! command -v cmake >/dev/null; then
  echo "Install CMake 3.25 or newer. With Homebrew, run brew install cmake." >&2
  exit 1
fi
cmake --version
python3 --version
python3 Scripts/check_macos.py host
echo "Testing addresses, search, library persistence and AppKit controls"
Scripts/test.sh --appkit
echo "Building and verifying the local app"
Scripts/build.sh
echo "Testing navigation, tab sleep, wake and shutdown"
python3 Scripts/smoke.py
echo "Orbit passed. Launch with: open build/Release/Orbit.app"
