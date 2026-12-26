#!/bin/bash
# Sign from the inside out. The optional local setting is a certificate
# fingerprint only. The certificate and private key stay in macOS Keychain.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
config="$root/.signing-identity"

if [[ ${1:-} == --configure ]]; then
  # macOS still ships Bash 3.2. Keep the selection portable to that shell.
  identities=()
  while read -r number fingerprint name; do
    if [[ $fingerprint =~ ^[[:xdigit:]]{40}$ && $name == '"Apple Development: '* ]]; then
      identities+=("$fingerprint")
      printf '%s) %s\n' "${#identities[@]}" "$name"
    fi
  done < <(security find-identity -v -p codesigning)
  if [[ ${#identities[@]} -eq 0 ]]; then
    echo "No valid Apple Development identity found. Check Xcode → Settings → Accounts → Manage Certificates." >&2
    exit 1
  fi
  read -r -p "Choose an Apple Development certificate number for this checkout: " choice
  if [[ ! $choice =~ ^[1-9][0-9]{0,3}$ || $choice -gt ${#identities[@]} ]]; then
    echo "Invalid selection. Your signing setting is unchanged." >&2
    exit 1
  fi
  if [[ -L $config ]]; then
    echo "Refusing to write a symlink at .signing-identity." >&2
    exit 1
  fi
  printf '%s\n' "${identities[choice-1]}" > "$config"
  echo "Saved the certificate fingerprint for Orbit. Rebuild to sign with it."
  exit 0
fi

app=${1:?Supply the path to Orbit.app or use --configure}
identity=-
if [[ ${GITHUB_ACTIONS:-} != true && -e $config ]]; then
  identity=$(cat "$config")
  if [[ ! $identity =~ ^[[:xdigit:]]{40}$ ]]; then
    echo "Invalid .signing-identity. Run Scripts/sign.sh --configure or remove the setting for ad hoc signing." >&2
    exit 1
  fi
fi
frameworks="$app/Contents/Frameworks"
cef="$frameworks/Chromium Embedded Framework.framework"
for binary in "$cef"/Libraries/*.dylib "$cef" "$frameworks"/*.app "$app"; do
  codesign --force --sign "$identity" "$binary"
done
