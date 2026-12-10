#!/bin/bash
# Generates a self-signed code-signing certificate for VoxFlow so macOS keeps
# Microphone and Accessibility permissions intact across updates and local builds.
#
# Usage:
#   scripts/setup-signing.sh                    # interactive: create cert, optionally install locally & print GitHub secret commands
#   scripts/setup-signing.sh --install-local    # also import into the login keychain
#   scripts/setup-signing.sh --out-dir <dir>    # write signing.p12 + signing.b64 into <dir> instead of a temp dir
set -euo pipefail

CERT_NAME="${CERT_NAME:-VoxFlow Self-Signed}"
DAYS="${DAYS:-3650}"
INSTALL_LOCAL=0
OUT_DIR=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install-local) INSTALL_LOCAL=1; shift ;;
    --out-dir) OUT_DIR="${2:?missing directory for --out-dir}"; shift 2 ;;
    -h|--help)
      sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/voxflow-signing.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
chmod 700 "$WORK_DIR"

PASSWORD="${SIGNING_PASSWORD:-$(openssl rand -base64 24 | tr -d '/+=')}"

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

openssl req -x509 -newkey rsa:2048 -nodes \
  -days "$DAYS" \
  -config "$WORK_DIR/openssl.cnf" \
  -keyout "$WORK_DIR/key.pem" \
  -out "$WORK_DIR/cert.pem" 2>/dev/null

PKCS12_ARGS=(-export -inkey "$WORK_DIR/key.pem" -in "$WORK_DIR/cert.pem" -name "$CERT_NAME" -out "$WORK_DIR/signing.p12" -passout "pass:$PASSWORD")
# OpenSSL 3 defaults to AES-256-CBC/PBES2, which macOS `security import` rejects without -legacy.
if openssl pkcs12 -help 2>&1 | grep -q -- '-legacy'; then
  PKCS12_ARGS+=(-legacy)
fi
openssl pkcs12 "${PKCS12_ARGS[@]}"

P12_B64="$(base64 < "$WORK_DIR/signing.p12" | tr -d '\n')"

if [[ -n "$OUT_DIR" ]]; then
  mkdir -p "$OUT_DIR"
  cp "$WORK_DIR/signing.p12" "$OUT_DIR/signing.p12"
  chmod 600 "$OUT_DIR/signing.p12"
  printf '%s\n' "$P12_B64" > "$OUT_DIR/signing.p12.b64"
  chmod 600 "$OUT_DIR/signing.p12.b64"
  printf '%s\n' "$PASSWORD" > "$OUT_DIR/signing.password"
  chmod 600 "$OUT_DIR/signing.password"
fi

if [[ "$INSTALL_LOCAL" -eq 1 ]]; then
  security import "$WORK_DIR/signing.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$PASSWORD" -T /usr/bin/codesign
  echo "Imported \"$CERT_NAME\" into your login keychain."
  echo "Local builds via scripts/bundle.sh will now automatically use it."
fi

cat <<EOF

Generated 10-year self-signed code-signing certificate: "$CERT_NAME"

1) Configure GitHub Actions release signing (run once in this repo):

   printf '%s' '$P12_B64' | gh secret set MACOS_SIGNING_P12
   printf '%s' '$PASSWORD' | gh secret set MACOS_SIGNING_PASSWORD

2) Once both secrets are set, every tagged release (v*) will be signed with the
   same certificate so macOS retains Microphone and Accessibility permissions
   across updates. (Upgrading from an older ad-hoc build requires one final
   permission grant; every update after that keeps its permissions.)

EOF
