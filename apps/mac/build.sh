#!/bin/zsh
# Builds Tally.app from scratch. Usage: ./build.sh
#   TALLY_CHANNEL=stable (default) → Tally.app       com.syntaxlabtechnology.tally
#   TALLY_CHANNEL=dev              → "Tally Dev.app" com.syntaxlabtechnology.tally.dev
# The channels install side by side with separate settings, Keychain items and widget app groups.
# Dev gets its own icon, an orange menu bar ring and a DEV badge, so the two never look alike.
# The widget extension ships inside as Contents/PlugIns/TallyWidgets.appex.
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
  stable) APP_NAME="Tally";     BUNDLE_ID="com.syntaxlabtechnology.tally";     ICON="AppIcon.icns" ;;
  dev)    APP_NAME="Tally Dev"; BUNDLE_ID="com.syntaxlabtechnology.tally.dev"; ICON="AppIcon-dev.icns" ;;
  *) echo "TALLY_CHANNEL must be 'stable' or 'dev' (got '$CHANNEL')" >&2; exit 1 ;;
esac

# Version is 0.<commit count>, as in Vitals. Dev appends -dev and stamps branch@sha, which
# Settings shows, so it is clear which checkout is running. The engine is built with the same
# version, so the app can tell its own engine from an older one still running.
VERSION="${TALLY_VERSION:-0.$(git rev-list --count HEAD 2>/dev/null || echo 0)}"
[[ "$CHANNEL" == "dev" ]] && VERSION="$VERSION-dev"

# The engine and CLI: one Bun binary (apps/cli), shipped as Contents/Helpers/tally.
command -v bun >/dev/null || { echo "Tally needs Bun to build its engine: https://bun.sh" >&2; exit 1; }
echo "Compiling engine…  [version: $VERSION]"
(cd ../cli && TALLY_VERSION="$VERSION" bun run build >/dev/null)
ENGINE="../cli/dist/tally"

echo "Compiling arm64…  [channel: $CHANNEL]"
swift build -c release --arch arm64
BIN="$(swift build --show-bin-path -c release --arch arm64)"
BINARY="$BIN/Tally"

# macOS app groups are team-prefixed and need no provisioning profile. The app writes widget.json
# there; the sandboxed widget extension reads it.
TEAM="MGH5K382YN"
GROUP="$TEAM.$BUNDLE_ID"

APP="build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers"
cp "$BINARY" "$APP/Contents/MacOS/Tally"
cp "$ENGINE" "$APP/Contents/Helpers/tally"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# App icon, rendered by Scripts/make-icon.swift (re-run it to change the design).
cp "Resources/$ICON" "$APP/Contents/Resources/AppIcon.icns"
# GPL-3.0: the license travels with the binary, so anyone passing the DMG on passes it too.
cp ../../LICENSE "$APP/Contents/Resources/LICENSE"

PB=/usr/libexec/PlistBuddy
if [[ "$CHANNEL" == "dev" ]]; then
  BUILD_INFO="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')@$(git rev-parse --short HEAD 2>/dev/null || echo '?')"
  "$PB" -c "Add :TallyBuildInfo string $BUILD_INFO" "$APP/Contents/Info.plist"
fi
"$PB" -c "Set :TallyChannel $CHANNEL" "$APP/Contents/Info.plist"
"$PB" -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
"$PB" -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
"$PB" -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP/Contents/Info.plist"
"$PB" -c "Set :CFBundleName $APP_NAME" "$APP/Contents/Info.plist"
"$PB" -c "Set :CFBundleDisplayName $APP_NAME" "$APP/Contents/Info.plist"
# tally://open (tally-dev:// for dev) opens the panel; `tally open` uses it.
SCHEME="tally"; [[ "$CHANNEL" == "dev" ]] && SCHEME="tally-dev"
"$PB" -c "Add :CFBundleURLTypes array" -c "Add :CFBundleURLTypes:0 dict" \
  -c "Add :CFBundleURLTypes:0:CFBundleURLName string $BUNDLE_ID" \
  -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes array" -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string $SCHEME" \
  "$APP/Contents/Info.plist"
"$PB" -c "Add :TallyAppGroup string $GROUP" "$APP/Contents/Info.plist"
echo "Version $VERSION  ($APP_NAME · $BUNDLE_ID)"

# The widget extension. SwiftPM builds it as a plain executable (TallyWidgets); this wraps it in
# an .appex with its own Info.plist and the App Intents metadata Xcode would normally extract,
# which the widget edit sheet reads.
APPEX="$APP/Contents/PlugIns/TallyWidgets.appex"
mkdir -p "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"
cp "$BIN/TallyWidgets" "$APPEX/Contents/MacOS/TallyWidgets"
cp Resources/TallyWidgets-Info.plist "$APPEX/Contents/Info.plist"
"$PB" -c "Set :CFBundleIdentifier $BUNDLE_ID.widgets" -c "Set :CFBundleShortVersionString $VERSION" \
  -c "Set :CFBundleVersion $VERSION" -c "Set :TallyAppGroup $GROUP" -c "Set :TallyURLScheme $SCHEME" \
  -c "Set :CFBundleDisplayName $APP_NAME" "$APPEX/Contents/Info.plist"

echo "Extracting widget App Intents metadata…"
INTENTS="$(mktemp -d)"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
TOOLCHAIN="$DEVELOPER_DIR_PATH/Toolchains/XcodeDefault.xctoolchain"
# A type-checking pass that records the intents' compile-time values; it emits nothing that ships.
xcrun swiftc -wmo -parse-as-library -emit-module -emit-module-path "$INTENTS/TallyWidgets.swiftmodule" \
  -module-name TallyWidgets -target arm64-apple-macos15.0 -sdk "$SDK" -swift-version 6 -I "$BIN" -I "$BIN/Modules" \
  -emit-const-values-path "$INTENTS/TallyWidgets.swiftconstvalues" \
  -Xfrontend -const-gather-protocols-file -Xfrontend "$PWD/Resources/app-intents-protocols.json" \
  Sources/TallyWidgets/*.swift
print -l "$PWD"/Sources/TallyWidgets/*.swift > "$INTENTS/sources"
print -l "$INTENTS/TallyWidgets.swiftconstvalues" > "$INTENTS/constvalues"
: > "$INTENTS/none"
xcrun appintentsmetadataprocessor --toolchain-dir "$TOOLCHAIN" --module-name TallyWidgets --sdk-root "$SDK" \
  --xcode-version "$(xcodebuild -version | sed -n 's/^Build version //p')" --platform-family macOS --deployment-target 15.0 \
  --bundle-identifier "$BUNDLE_ID.widgets" --output "$APPEX/Contents/Resources" --target-triple arm64-apple-macos15.0 \
  --binary-file "$APPEX/Contents/MacOS/TallyWidgets" --source-file-list "$INTENTS/sources" \
  --metadata-file-list "$INTENTS/none" --static-metadata-file-list "$INTENTS/none" \
  --swift-const-vals-list "$INTENTS/constvalues" --compile-time-extraction --deployment-aware-processing \
  --no-app-shortcuts-localization --force 2>&1 | grep -v "^[0-9-]* [0-9:.]* appintentsmetadataprocessor" || true
rm -rf "$INTENTS"
[[ -f "$APPEX/Contents/Resources/Metadata.appintents/extract.actionsdata" ]] \
  || { echo "App Intents metadata missing from the widget extension." >&2; exit 1; }

# Entitlements with this channel's app group.
ENTITLEMENTS="$(mktemp -d)"
cp Resources/Tally.entitlements Resources/TallyWidgets.entitlements "$ENTITLEMENTS/"
for f in "$ENTITLEMENTS"/*.entitlements; do "$PB" -c "Set :com.apple.security.application-groups:0 $GROUP" "$f"; done

# Signing. Keychain "Always Allow" is granted to the app's signing identity. An ad-hoc signature
# is a hash of the binary, so every rebuild would look like a new app and ask for the API keys
# again. The Syntax Labs Developer ID gives every build the same identity (team MGH5K382YN), so
# one "Always Allow" lasts. Override with CODESIGN_IDENTITY; "-" forces ad-hoc. Falls back to
# ad-hoc on Macs without the certificate.
SIGN_IDENTITY="${CODESIGN_IDENTITY:-Developer ID Application: Syntax Labs (Private) Limited (MGH5K382YN)}"
if [[ "$SIGN_IDENTITY" != "-" ]] && ! security find-identity -v -p codesigning | grep -qF "\"$SIGN_IDENTITY\""; then
  echo "warning: \"$SIGN_IDENTITY\" not in the keychain; signing ad-hoc (Keychain will ask again after each rebuild)." >&2
  SIGN_IDENTITY="-"
fi
# Local builds skip the secure timestamp (a network round trip). Notarization needs it, so the
# release job sets TALLY_TIMESTAMP=1.
TIMESTAMP="--timestamp=none"
[[ "${TALLY_TIMESTAMP:-0}" == "1" && "$SIGN_IDENTITY" != "-" ]] && TIMESTAMP="--timestamp"
# Inside out: the engine first, with Bun's JIT entitlements and a stable identifier. Keychain trust
# follows identifier + team, so every build reads the keys the previous one saved.
codesign --force --options runtime "$TIMESTAMP" --entitlements Resources/engine.entitlements \
  --identifier "$BUNDLE_ID.engine" --sign "$SIGN_IDENTITY" "$APP/Contents/Helpers/tally"
codesign --force --options runtime "$TIMESTAMP" --entitlements "$ENTITLEMENTS/TallyWidgets.entitlements" \
  --sign "$SIGN_IDENTITY" "$APPEX"
codesign --force --options runtime "$TIMESTAMP" --entitlements "$ENTITLEMENTS/Tally.entitlements" --sign "$SIGN_IDENTITY" "$APP"
rm -rf "$ENTITLEMENTS"
echo "Signed: $(codesign -dr - "$APP" 2>&1 | sed -n 's/^#* *designated => //p' | cut -c1-90)"
echo "Done → $PWD/$APP"
