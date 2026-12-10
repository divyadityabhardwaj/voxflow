#!/bin/bash
# Copies the whisper binaries into a built app, signs it, and fails if
# anything still links a Homebrew library (the app must run without Homebrew).
#
# Usage: scripts/bundle.sh <path/to/voxflow.app> <deps prefix>
# SIGN_IDENTITY picks the certificate; unset auto-detects "VoxFlow Self-Signed"
# if present in the keychain and otherwise falls back to ad-hoc ("-").
# SIGN_KEYCHAIN scopes identity lookup and signing to a specific keychain.
set -euo pipefail

APP="${1:?usage: $0 <app> <deps prefix>}"
PREFIX="${2:?usage: $0 <app> <deps prefix>}"
MACOS="$APP/Contents/MacOS"
MAIN="$MACOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist")"

cp "$PREFIX/bin/whisper-cli" "$PREFIX/bin/whisper-server" "$MACOS/"
# The updater has only Go standard-library dependencies and runs after VoxFlow exits.
ARCH="$(lipo -archs "$MAIN")"
case "$ARCH" in
  arm64) ;;
  x86_64) ARCH=amd64 ;;
  *) echo "Unsupported updater architecture: $ARCH" >&2; exit 1 ;;
esac
CGO_ENABLED=0 GOOS=darwin GOARCH="$ARCH" go build -trimpath -o "$MACOS/voxflow-updater" ./cmd/voxflow-updater

IDENTITY="${SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -p codesigning ${SIGN_KEYCHAIN:+"$SIGN_KEYCHAIN"} |
    awk '/"VoxFlow Self-Signed"/ && !seen[$2]++ {print $2}')"
  if [[ "$IDENTITY" == *$'\n'* ]]; then
    echo "Multiple VoxFlow signing identities found. Set SIGN_IDENTITY to the SHA-1 of your original certificate." >&2
    exit 1
  elif [[ -z "$IDENTITY" ]]; then
    IDENTITY="-"
    echo "warning: signing ad-hoc (-); macOS will reset Microphone/Accessibility permissions on rebuild." >&2
    echo "         Run scripts/setup-signing.sh --install-local for a stable local signing identity." >&2
  fi
fi

sign_args=(--force --sign "$IDENTITY")
if [[ -n "${SIGN_KEYCHAIN:-}" ]]; then
  sign_args+=(--keychain "$SIGN_KEYCHAIN")
fi
# Sign nested executables inside-out before signing the outer app bundle.
for target in "$MACOS/whisper-cli" "$MACOS/whisper-server" "$MACOS/voxflow-updater" "$APP"; do
  codesign "${sign_args[@]}" "$target"
done
codesign --verify --deep --strict "$APP"

status=0
for bin in "$MAIN" "$MACOS/whisper-cli" "$MACOS/whisper-server" "$MACOS/voxflow-updater"; do
	otool -L "$bin"
	# The bundle ships no dylibs, so any @rpath reference is unresolvable too.
	if otool -L "$bin" | grep -E '/opt/homebrew|/usr/local|@rpath'; then
		echo "error: $bin links a library that won't exist on a user's Mac" >&2
		status=1
	fi
done
exit $status
