#!/bin/bash
set -euo pipefail
export COPYFILE_DISABLE=1

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=version.sh
source "$ROOT/Installer/version.sh"
BUILD_DIR="$ROOT/Installer/build"
VERSION="$(patchmgr_pkg_version)"
IDENTIFIER="virtualpete.patchmgr.uninstall"
SCRIPTS="$BUILD_DIR/uninstall-scripts"

mkdir -p "$SCRIPTS"
cp "$ROOT/Installer/scripts/uninstall" "$SCRIPTS/postinstall"
chmod 755 "$SCRIPTS/postinstall"
xattr -cr "$SCRIPTS" || true

pkgbuild \
  --nopayload \
  --scripts "$SCRIPTS" \
  --identifier "$IDENTIFIER" \
  --version "$VERSION" \
  "$BUILD_DIR/UninstallPatchMgr-component.pkg"

sed "/<pkg-ref /s/version=\"[^\"]*\"/version=\"${VERSION}\"/" \
  "$ROOT/Installer/Distribution-uninstall.xml" > "$BUILD_DIR/Distribution-uninstall.xml"

productbuild \
  --distribution "$BUILD_DIR/Distribution-uninstall.xml" \
  --package-path "$BUILD_DIR" \
  "$BUILD_DIR/UninstallPatchMgr-${VERSION}.pkg"

echo "Built $BUILD_DIR/UninstallPatchMgr-${VERSION}.pkg"
