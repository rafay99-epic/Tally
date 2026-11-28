#!/bin/zsh
# Builds Tally.app from scratch. Usage: ./build.sh
#   TALLY_CHANNEL=stable (default) → Tally.app       com.syntaxlabtechnology.tally
#   TALLY_CHANNEL=dev              → "Tally Dev.app" com.syntaxlabtechnology.tally.dev
# The channels install side by side with separate settings and Keychain items.
set -euo pipefail
cd "$(dirname "$0")"

DEVELOPER_DIR_PATH="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
if [[ -z "$DEVELOPER_DIR_PATH" || ! -x "$DEVELOPER_DIR_PATH/usr/bin/xcodebuild" ]]; then
  echo "Tally needs full Xcode (SwiftUI macros are not in Command Line Tools)." >&2
  echo "  sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer" >&2
  exit 1
fi

CHANNEL="${TALLY_CHANNEL:-stable}"
case "$CHANNEL" in
  stable) APP_NAME="Tally";     BUNDLE_ID="com.syntaxlabtechnology.tally" ;;
  dev)    APP_NAME="Tally Dev"; BUNDLE_ID="com.syntaxlabtechnology.tally.dev" ;;
  *) echo "TALLY_CHANNEL must be 'stable' or 'dev' (got '$CHANNEL')" >&2; exit 1 ;;
esac

echo "Compiling arm64…  [channel: $CHANNEL]"
swift build -c release --arch arm64
BINARY="$(swift build --show-bin-path -c release --arch arm64)/Tally"

APP="build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/Tally"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Version is 0.<commit count>, as in Vitals. Dev appends -dev.
PB=/usr/libexec/PlistBuddy
VERSION="${TALLY_VERSION:-0.$(git rev-list --count HEAD 2>/dev/null || echo 0)}"
[[ "$CHANNEL" == "dev" ]] && VERSION="$VERSION-dev"
"$PB" -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
"$PB" -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
"$PB" -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP/Contents/Info.plist"
"$PB" -c "Set :CFBundleName $APP_NAME" "$APP/Contents/Info.plist"
"$PB" -c "Set :CFBundleDisplayName $APP_NAME" "$APP/Contents/Info.plist"
echo "Version $VERSION  ($APP_NAME · $BUNDLE_ID)"

# Signing. Ad-hoc (the default) gives every build a new identity, so macOS asks again for
# Keychain access to saved keys after each rebuild ("Always Allow" once per build).
# A stable identity avoids that: CODESIGN_IDENTITY="Developer ID Application: …" ./build.sh
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" != "-" ]] && ! security find-identity -p codesigning | grep -qF "\"$SIGN_IDENTITY\""; then
  echo "CODESIGN_IDENTITY=\"$SIGN_IDENTITY\" not in the keychain; signing ad-hoc." >&2
  SIGN_IDENTITY="-"
fi
codesign --force --options runtime --sign "$SIGN_IDENTITY" "$APP"
echo "Done → $PWD/$APP"
