#!/bin/bash
# Ad hoc local development signatures, inside out. No distribution identity.
set -euo pipefail
app=$1
frameworks="$app/Contents/Frameworks"
cef="$frameworks/Chromium Embedded Framework.framework"
for binary in "$cef"/Libraries/*.dylib "$cef" "$frameworks"/*.app "$app"; do
  codesign --force --sign - "$binary"
done
