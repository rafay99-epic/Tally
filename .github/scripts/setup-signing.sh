#!/bin/bash
# CI: import the Syntax Labs Developer ID certificate into a throwaway keychain and export
# CODESIGN_IDENTITY, which build.sh and make-dmg.sh read. Released builds then carry the same
# signature as local ones, so Keychain grants for saved API keys survive updates.
# (Adapted from Vitals.)
#
# Inputs (environment):
#   MACOS_SIGN_CERT_P12_FILE  path to the .p12, as written by the Envpilot action
#   MACOS_SIGN_CERT_PASSWORD  its password, from Envpilot
#
# MUST run only in a trusted context (push to main), NEVER in a pull_request job: a pull request
# from a fork could read the certificate. When an input is missing it warns and exits 0, so the
# build falls back to ad-hoc and a missing secret never fails a release.
set -euo pipefail
P12="${MACOS_SIGN_CERT_P12_FILE:-}"
if [ -z "$P12" ] || [ ! -f "$P12" ] || [ -z "${MACOS_SIGN_CERT_PASSWORD:-}" ]; then
  echo "::warning::No signing certificate from Envpilot; building ad-hoc. Users will be asked for Keychain access again after each update."
  # Envpilot also exports a CODESIGN_IDENTITY name; without the certificate it must not reach the
  # build or the notarize step.
  echo "CODESIGN_IDENTITY=-" >> "$GITHUB_ENV"
  exit 0
fi
KEYCHAIN="$RUNNER_TEMP/app-signing.keychain-db"
KEYCHAIN_PW="$(openssl rand -base64 24)"
security create-keychain -p "$KEYCHAIN_PW" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PW" "$KEYCHAIN"
security import "$P12" -k "$KEYCHAIN" -P "$MACOS_SIGN_CERT_PASSWORD" -T /usr/bin/codesign
# The .p12 is not needed after import. The keychain stays: the build needs it, and the runner is
# discarded after the job.
rm -f "$P12"
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PW" "$KEYCHAIN" >/dev/null
existing_keychains=()
while IFS= read -r kc; do
  kc="${kc//\"/}"; kc="${kc#"${kc%%[![:space:]]*}"}"
  [ -n "$kc" ] && existing_keychains+=("$kc")
done < <(security list-keychains -d user)
security list-keychains -d user -s "$KEYCHAIN" "${existing_keychains[@]}"
IDENTITY="$(security find-identity -v -p codesigning "$KEYCHAIN" | sed -n 's/.*"\(.*\)".*/\1/p' | head -1)"
[ -n "$IDENTITY" ] || { echo "::error::No code-signing identity found after import."; exit 1; }
echo "CODESIGN_IDENTITY=$IDENTITY" >> "$GITHUB_ENV"
echo "Configured signing identity: $IDENTITY"
