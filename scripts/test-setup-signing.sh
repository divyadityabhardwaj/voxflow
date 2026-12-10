#!/bin/bash
set -euo pipefail
umask 077

work="$(mktemp -d)"
export SIGN_KEYCHAIN="$work/test.keychain-db"
export CERT_NAME="VoxFlow Setup Test"
backup="$work/signing backup"
setup="$(dirname "$0")/setup-signing.sh"
trap 'security delete-keychain "$SIGN_KEYCHAIN" >/dev/null 2>&1 || true; rm -rf "$work"' EXIT
keychain_password="$(openssl rand -hex 16)"
security create-keychain -p "$keychain_password" "$SIGN_KEYCHAIN"
security unlock-keychain -p "$keychain_password" "$SIGN_KEYCHAIN"

"$setup" --out-dir "$backup" --install-local > "$work/log" 2>&1
cp "$backup/signing.p12" "$work/original.p12"
"$setup" --out-dir "$backup" --install-local >> "$work/log" 2>&1
cmp "$work/original.p12" "$backup/signing.p12"
base64 --decode < "$backup/signing.p12.b64" | cmp "$work/original.p12" -
for file in "$backup"/signing.*; do
  [[ "$(stat -f %Lp "$file")" == 600 ]]
done
for secret in signing.p12.b64 signing.password; do
  if grep -Fq -f "$backup/$secret" "$work/log"; then
    echo "Setup printed $secret." >&2
    exit 1
  fi
done

if "$setup" --out-dir "$work/second" > "$work/second.log" 2>&1; then
  echo "Setup generated a replacement for an installed identity." >&2
  exit 1
fi
grep -q 'already installed' "$work/second.log"
[[ ! -e "$work/second/signing.p12" ]]
