#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Lumi"
DISPLAY_NAME="Lumi 流光"
LEGACY_APP="/Applications/Touch Bar.app"
DEST_APP="/Applications/${APP_NAME}.app"
DERIVED_DATA="${DERIVED_DATA_PATH:-$HOME/Library/Caches/LumiBuild}"

SIGN_IDENTITY="${POCK_SIGN_IDENTITY:-Touch Bar Local Signing}"
if [[ "$SIGN_IDENTITY" != "-" ]] && \
   ! security find-identity -p codesigning "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null | grep -qF "\"$SIGN_IDENTITY\""; then
  if [[ "${ALLOW_ADHOC:-0}" == "1" ]]; then
    echo "warning: signing identity '$SIGN_IDENTITY' not found, ALLOW_ADHOC=1 -> using ad-hoc signature." >&2
    echo "warning: macOS Accessibility permission will be reset for this build." >&2
    SIGN_IDENTITY="-"
  else
    echo "error: signing identity '$SIGN_IDENTITY' not found in login keychain." >&2
    echo "       Unlock the keychain / re-import the certificate, or rerun with ALLOW_ADHOC=1" >&2
    echo "       (ad-hoc signing resets the Accessibility permission)." >&2
    exit 1
  fi
fi

# The CocoaPods target is "Lumi"; regenerate Pods (keeps use_frameworks!) when its support files are missing.
if [[ ! -d "$ROOT_DIR/Pods/Target Support Files/Pods-Lumi" || ! -f "$ROOT_DIR/Lumi.xcworkspace/contents.xcworkspacedata" ]]; then
  echo "==> pod install (Pods target renamed to Lumi)"
  # CocoaPods lives in the user gem dir of the system Ruby 2.6 (see CLAUDE.md).
  (cd "$ROOT_DIR" && PATH="$HOME/.gem/ruby/2.6.0/bin:$PATH" LANG=en_US.UTF-8 RUBYOPT="-rlogger" pod install)
fi

echo "==> Building Lumi (Release), signing with: $SIGN_IDENTITY"
# Let Xcode sign every target (app, Relaunch, QLLumiWidget, Pods frameworks)
# with the local certificate and each target's own entitlements.
# Hardened runtime stays off (as with the previous re-sign): third-party .pock widgets run
# in-process and may send Apple Events or load ad-hoc signed code, which the hardened
# runtime would block without extra entitlements.
xcodebuild \
  -workspace "$ROOT_DIR/Lumi.xcworkspace" \
  -scheme Lumi \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
  CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM= \
  OTHER_CODE_SIGN_FLAGS="--timestamp=none" \
  ENABLE_HARDENED_RUNTIME=NO \
  ENABLE_USER_SCRIPT_SANDBOXING=NO \
  build

BUILT_APP="$DERIVED_DATA/Build/Products/Release/Lumi.app"
if [[ ! -d "$BUILT_APP" ]]; then
  echo "error: built app not found at $BUILT_APP" >&2
  exit 1
fi

echo "==> Quitting running Lumi / Touch Bar / Pock instances..."
osascript -e 'quit app id "io.github.affectfuturetechnology.lumi"' 2>/dev/null || true
osascript -e 'quit app "Touch Bar"' 2>/dev/null || true
osascript -e 'quit app "Pock"' 2>/dev/null || true
pkill -x Pock 2>/dev/null || true
pkill -x Lumi 2>/dev/null || true
pkill -f "mediaremote-adapter.pl" 2>/dev/null || true
sleep 1

echo "==> Installing to $DEST_APP..."
rm -rf "$DEST_APP"
# Old build of this fork (pre-rename, shared Pock bundle ID): replaced by Lumi.app; moved to Trash, not deleted.
if [[ -d "$LEGACY_APP" ]]; then
  mv "$LEGACY_APP" "$HOME/.Trash/Touch Bar $(date +%Y%m%d-%H%M%S).app"
fi
cp -R "$BUILT_APP" "$DEST_APP"

# Brand names (the executable is "Lumi")
PLIST="$DEST_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Delete :CFBundleDisplayName" "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string $DISPLAY_NAME" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$PLIST"

# Info.plist changed after the build: re-seal only the outer bundle, keeping the
# entitlements / hardened runtime flags Xcode applied. No --deep: nested code is
# already signed by Xcode with its own entitlements.
echo "==> Re-sealing $DEST_APP ..."
codesign --force --timestamp=none \
  --preserve-metadata=identifier,entitlements,requirements,flags,runtime \
  --sign "$SIGN_IDENTITY" "$DEST_APP"
codesign --verify --strict "$DEST_APP"

echo "==> Launching $DEST_APP..."
open "$DEST_APP"

echo "Done! Installed and launched: $DEST_APP"
