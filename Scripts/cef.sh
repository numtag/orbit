#!/bin/bash
# Keep the build scripts' existing interface. Only the SDK path goes to stdout.
set -euo pipefail
exec python3 "$(dirname "$0")/cef.py" install
