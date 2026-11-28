#!/bin/zsh
# Packages build/Tally.app into build/Tally.dmg: the app next to an Applications shortcut.
# Runs ./build.sh first if the app is missing.
# Usage: ./make-dmg.sh
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Tally.app"
OUT="build/Tally.dmg"
STAGE="build/dmg-stage"
[[ -d "$APP" ]] || ./build.sh

rm -rf "$STAGE" "$OUT"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

hdiutil create -volname "Tally" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$OUT" >/dev/null
rm -rf "$STAGE"

# Sign the image with the same identity as the app, when there is one. Notarization needs a
# secure timestamp on the image too, so the release job's TALLY_TIMESTAMP=1 applies here as well.
if [[ -n "${CODESIGN_IDENTITY:-}" && "$CODESIGN_IDENTITY" != "-" ]]; then
  TIMESTAMP="--timestamp=none"
  [[ "${TALLY_TIMESTAMP:-0}" == "1" ]] && TIMESTAMP="--timestamp"
  codesign --force "$TIMESTAMP" --sign "$CODESIGN_IDENTITY" "$OUT"
fi
echo "Done → $PWD/$OUT"
