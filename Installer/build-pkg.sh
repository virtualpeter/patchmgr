#!/bin/bash
set -euo pipefail
export COPYFILE_DISABLE=1

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=version.sh
source "$ROOT/Installer/version.sh"
PROJECT="$ROOT/PatchMgr/PatchMgr.xcodeproj"
BUILD_DIR="$ROOT/Installer/build"
PAYLOAD="$BUILD_DIR/payload"
PRODUCTS="${PRODUCTS_DIR:-}"
VERSION="$(patchmgr_pkg_version)"
IDENTIFIER="virtualpete.patchmgr.pkg"

if [[ -z "$PRODUCTS" ]]; then
  echo "Set PRODUCTS_DIR to the Xcode Debug or Release products directory." >&2
  exit 1
fi

rm -rf "$BUILD_DIR"
mkdir -p "$PAYLOAD/Applications"
mkdir -p "$PAYLOAD/Library/Application Support/PatchMgr/bin"
mkdir -p "$PAYLOAD/Library/Application Support/PatchMgr/Frameworks"
mkdir -p "$PAYLOAD/Library/Application Support/PatchMgr/Inbox"
mkdir -p "$PAYLOAD/Library/Application Support/PatchMgr/Staging"
mkdir -p "$PAYLOAD/Library/Application Support/PatchMgr/Quarantine"
mkdir -p "$PAYLOAD/Library/Application Support/PatchMgr/State"
mkdir -p "$PAYLOAD/Library/LaunchDaemons"
mkdir -p "$PAYLOAD/Library/LaunchAgents"
mkdir -p "$BUILD_DIR/scripts"

ditto --norsrc --noextattr "$PRODUCTS/PatchMgr.app" "$PAYLOAD/Applications/PatchMgr.app"
rm -rf "$PAYLOAD/Applications/PatchMgr.app/Contents/PlugIns"
mkdir -p "$PAYLOAD/Applications/PatchMgr.app/Contents/Frameworks"
if [[ ! -d "$PAYLOAD/Applications/PatchMgr.app/Contents/Frameworks/PatchMgrKit.framework" ]]; then
  ditto --norsrc --noextattr "$PRODUCTS/PatchMgrKit.framework" "$PAYLOAD/Applications/PatchMgr.app/Contents/Frameworks/PatchMgrKit.framework"
fi
ditto --norsrc --noextattr "$PRODUCTS/PatchMgrDaemon" "$PAYLOAD/Library/Application Support/PatchMgr/bin/PatchMgrDaemon"
ditto --norsrc --noextattr "$PRODUCTS/PatchMgrAgent" "$PAYLOAD/Library/Application Support/PatchMgr/bin/PatchMgrAgent"
ditto --norsrc --noextattr "$PRODUCTS/PatchMgrKit.framework" "$PAYLOAD/Library/Application Support/PatchMgr/Frameworks/PatchMgrKit.framework"
cp "$ROOT/Installer/launchd/virtualpete.patchmgr.daemon.plist" "$PAYLOAD/Library/LaunchDaemons/"
cp "$ROOT/Installer/launchd/virtualpete.patchmgr.agent.plist" "$PAYLOAD/Library/LaunchAgents/"
cp "$ROOT/Installer/scripts/postinstall" "$BUILD_DIR/scripts/postinstall"
chmod 755 "$BUILD_DIR/scripts/postinstall"
chmod 755 "$PAYLOAD/Library/Application Support/PatchMgr/bin/PatchMgrDaemon"
chmod 755 "$PAYLOAD/Library/Application Support/PatchMgr/bin/PatchMgrAgent"

if [[ -n "${PATCHMGR_CODESIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$PATCHMGR_CODESIGN_IDENTITY" --identifier virtualpete.patchmgr.kit \
    "$PAYLOAD/Library/Application Support/PatchMgr/Frameworks/PatchMgrKit.framework"
  codesign --force --options runtime --timestamp --sign "$PATCHMGR_CODESIGN_IDENTITY" --identifier virtualpete.patchmgr.kit \
    "$PAYLOAD/Applications/PatchMgr.app/Contents/Frameworks/PatchMgrKit.framework"
  codesign --force --options runtime --timestamp --sign "$PATCHMGR_CODESIGN_IDENTITY" --identifier virtualpete.patchmgr.daemon \
    "$PAYLOAD/Library/Application Support/PatchMgr/bin/PatchMgrDaemon"
  codesign --force --options runtime --timestamp --sign "$PATCHMGR_CODESIGN_IDENTITY" --identifier virtualpete.patchmgr.agent \
    "$PAYLOAD/Library/Application Support/PatchMgr/bin/PatchMgrAgent"
  codesign --force --options runtime --timestamp --sign "$PATCHMGR_CODESIGN_IDENTITY" --identifier virtualpete.patchmgr \
    "$PAYLOAD/Applications/PatchMgr.app"
fi

xattr -cr "$PAYLOAD" || true
dot_clean -m "$PAYLOAD" || true
find "$PAYLOAD" -name '._*' -delete
pkgbuild \
  --root "$PAYLOAD" \
  --scripts "$BUILD_DIR/scripts" \
  --identifier "$IDENTIFIER" \
  --version "$VERSION" \
  --install-location / \
  --filter '\.DS_Store$' \
  --filter '/\.svn$' \
  --filter '/CVS$' \
  --filter '(^|/)\._' \
  "$BUILD_DIR/PatchMgr-component.pkg"

sed "/<pkg-ref /s/version=\"[^\"]*\"/version=\"${VERSION}\"/" \
  "$ROOT/Installer/Distribution.xml" > "$BUILD_DIR/Distribution.xml"

productbuild \
  --distribution "$BUILD_DIR/Distribution.xml" \
  --package-path "$BUILD_DIR" \
  "$BUILD_DIR/PatchMgr-${VERSION}.pkg"

echo "Built $BUILD_DIR/PatchMgr-${VERSION}.pkg"
