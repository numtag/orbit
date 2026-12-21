#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version='156.0.35+gee5e2fa+chromium-156.0.8078.149'
platform=macosarm64
sha=0e5581353f2afa0dcc514a11e64a69e3b168da04d5e85d92b8c820b69847d6fd
name="cef_binary_${version}_${platform}_minimal"
mkdir -p .vendor
cd .vendor
if [[ ! -f "$name/.installed-$sha" ]]; then
  tmp=$(mktemp -d "$PWD/.download.XXXXXXXX")
  trap 'rm -rf "$tmp"' EXIT
  curl -fSL --retry 3 --proto '=https' "https://cef-builds.spotifycdn.com/${name//+/%2B}.tar.xz" -o "$tmp/cef.tar.xz"
  (cd "$tmp"; echo "$sha  cef.tar.xz" | shasum -a 256 -c - >&2; tar -xf cef.tar.xz)
  touch "$tmp/$name/.installed-$sha"
  mv "$tmp/$name" "$PWD/"
fi
echo "$PWD/$name"
