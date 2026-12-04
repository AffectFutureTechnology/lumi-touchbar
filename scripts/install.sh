#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Touch Bar"
DEST_APP="/Applications/${APP_NAME}.app"
DERIVED_DATA="${DERIVED_DATA_PATH:-$HOME/Library/Caches/TouchBarBuild/pock}"

echo "==> Building Pock (Release)..."
xcodebuild \
  -workspace "$ROOT_DIR/Pock.xcworkspace" \
  -scheme Pock \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGN_IDENTITY=- \
  DEVELOPMENT_TEAM= \
  ENABLE_USER_SCRIPT_SANDBOXING=NO \
  build

BUILT_APP="$DERIVED_DATA/Build/Products/Release/Pock.app"
if [[ ! -d "$BUILT_APP" ]]; then
  echo "error: built app not found at $BUILT_APP" >&2
  exit 1
fi

echo "==> Quitting running Pock / Touch Bar instances..."
osascript -e 'quit app "Touch Bar"' 2>/dev/null || true
osascript -e 'quit app "Pock"' 2>/dev/null || true
pkill -x Pock 2>/dev/null || true
pkill -f "mediaremote-adapter.pl" 2>/dev/null || true
sleep 1

echo "==> Installing to $DEST_APP..."
rm -rf "$DEST_APP"
cp -R "$BUILT_APP" "$DEST_APP"

# Set display name to "Touch Bar" while keeping bundle identifier & executable intact
/usr/libexec/PlistBuddy -c "Delete :CFBundleDisplayName" "$DEST_APP/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string $APP_NAME" "$DEST_APP/Contents/Info.plist"

SIGN_IDENTITY="${POCK_SIGN_IDENTITY:-Touch Bar Local Signing}"
if ! security find-identity -p codesigning "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null | grep -q "$SIGN_IDENTITY"; then
  SIGN_IDENTITY="-"
fi

echo "==> Signing $DEST_APP with identity: $SIGN_IDENTITY ..."
codesign --force --deep --timestamp=none --sign "$SIGN_IDENTITY" "$DEST_APP"

echo "==> Launching $DEST_APP..."
open "$DEST_APP"

echo "Done! Installed and launched: $DEST_APP"
