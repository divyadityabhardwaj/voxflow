#!/bin/bash
# Create or reuse the signing files that keep VoxFlow's macOS permissions stable.
#
# Usage:
#   scripts/setup-signing.sh                    # save files in ~/.voxflow/signing
#   scripts/setup-signing.sh --install-local    # also import into the login keychain
#   scripts/setup-signing.sh --out-dir <dir>    # use a different backup directory
set -euo pipefail
umask 077

CERT_NAME="${CERT_NAME:-VoxFlow Self-Signed}"
DAYS="${DAYS:-3650}"
INSTALL_LOCAL=0
OUT_DIR="$HOME/.voxflow/signing"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install-local) INSTALL_LOCAL=1; shift ;;
    --out-dir) OUT_DIR="${2:?missing directory for --out-dir}"; shift 2 ;;
    -h|--help)
      sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

INSTALLED=""
if command -v security >/dev/null; then
  INSTALLED="$(security find-identity -p codesigning ${SIGN_KEYCHAIN:+"$SIGN_KEYCHAIN"} |
    awk -v name="\"$CERT_NAME\"" 'index($0, name) && !seen[$2]++ {print $2}')"
elif [[ "$INSTALL_LOCAL" -eq 1 ]]; then
  echo "Local installation requires the macOS security tool." >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd -P)"
P12="$OUT_DIR/signing.p12"
P12_B64="$OUT_DIR/signing.p12.b64"
PASSWORD_FILE="$OUT_DIR/signing.password"
PKCS12=(openssl pkcs12)
# macOS security import needs the legacy PKCS#12 format when using OpenSSL 3.
if openssl pkcs12 -help 2>&1 | grep -- '-legacy' >/dev/null; then
  PKCS12+=(-legacy)
fi

if [[ -s "$P12" && -s "$P12_B64" && -s "$PASSWORD_FILE" ]]; then
  if ! base64 --decode < "$P12_B64" | cmp -s "$P12" -; then
    echo "The saved PKCS#12 files disagree. Restore both from the same signing backup." >&2
    exit 1
  fi
  echo "Reusing the signing files in $OUT_DIR."
else
  for file in "$P12" "$P12_B64" "$PASSWORD_FILE"; do
    if [[ -e "$file" || -L "$file" ]]; then
      echo "Incomplete signing backup in $OUT_DIR. Restore the original files before continuing." >&2
      exit 1
    fi
  done
  if [[ -n "$INSTALLED" ]]; then
    echo "A signing identity named \"$CERT_NAME\" is already installed. Use its original signing backup." >&2
    exit 1
  fi

  WORK_DIR="$(mktemp -d "$OUT_DIR/.setup-signing.XXXXXX")"
  trap 'rm -rf "$WORK_DIR"' EXIT
  password="${SIGNING_PASSWORD:-$(openssl rand -hex 24)}"
  printf '%s' "$password" > "$WORK_DIR/signing.password"
  cat > "$WORK_DIR/openssl.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = v3_codesign
prompt = no

[dn]
CN = ${CERT_NAME}

[v3_codesign]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF

  openssl req -x509 -newkey rsa:2048 -nodes -days "$DAYS" -config "$WORK_DIR/openssl.cnf" \
    -keyout "$WORK_DIR/key.pem" -out "$WORK_DIR/cert.pem" 2>/dev/null
  "${PKCS12[@]}" -export -inkey "$WORK_DIR/key.pem" -in "$WORK_DIR/cert.pem" -name "$CERT_NAME" \
    -out "$WORK_DIR/signing.p12" -passout "file:$WORK_DIR/signing.password"
  base64 < "$WORK_DIR/signing.p12" | tr -d '\n' > "$WORK_DIR/signing.p12.b64"
  # Publish without overwriting another setup that finished during generation.
  for file in signing.password signing.p12 signing.p12.b64; do
    ln "$WORK_DIR/$file" "$OUT_DIR/$file"
  done
fi

fingerprint="$("${PKCS12[@]}" -in "$P12" -passin "file:$PASSWORD_FILE" -clcerts -nokeys | openssl x509 -noout -sha1 -fingerprint)"
fingerprint="${fingerprint#*=}"
if [[ -n "$INSTALLED" ]]; then
  if [[ "${fingerprint//:/}" != "$INSTALLED" ]]; then
    echo "The installed \"$CERT_NAME\" identity conflicts with this backup. Check the certificate before using it." >&2
    exit 1
  fi
  echo "The saved certificate is already installed."
elif [[ "$INSTALL_LOCAL" -eq 1 ]]; then
  security import "$P12" -k "${SIGN_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}" -P "$(<"$PASSWORD_FILE")" -T /usr/bin/codesign
fi

echo "Back up $OUT_DIR securely. For initial release setup, run these commands in the repository:"
printf '  gh secret set MACOS_SIGNING_P12 < %q\n' "$P12_B64"
printf '  gh secret set MACOS_SIGNING_PASSWORD < %q\n' "$PASSWORD_FILE"
