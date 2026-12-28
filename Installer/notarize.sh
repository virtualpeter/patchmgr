#!/bin/bash
set -euo pipefail

# Identity defaults to the first valid Developer ID from the keychain.
# Team ID is parsed from that identity. Notary profile falls back to
# BUDDY_NOTARY_PROFILE, matching crate/buddy.

if [[ -z "${PATCHMGR_CODESIGN_IDENTITY:-}" ]]; then
  PATCHMGR_CODESIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F '"' '/Developer ID Application/ { print $2; exit }')"
fi
if [[ -z "${PATCHMGR_PKG_SIGN_IDENTITY:-}" ]]; then
  PATCHMGR_PKG_SIGN_IDENTITY="$(security find-identity -v 2>/dev/null | awk -F '"' '/Developer ID Installer/ { print $2; exit }')"
fi
if [[ -z "${PATCHMGR_TEAM_ID:-}" ]]; then
  PATCHMGR_TEAM_ID="$(printf '%s' "$PATCHMGR_CODESIGN_IDENTITY" | sed -nE 's/.*\(([A-Z0-9]+)\)$/\1/p')"
fi
PATCHMGR_NOTARY_PROFILE="${PATCHMGR_NOTARY_PROFILE:-${BUDDY_NOTARY_PROFILE:-}}"

: "${PATCHMGR_CODESIGN_IDENTITY:?no Developer ID Application identity found}"
: "${PATCHMGR_PKG_SIGN_IDENTITY:?no Developer ID Installer identity found}"
: "${PATCHMGR_TEAM_ID:?could not derive Team ID from the Developer ID identity}"
: "${PATCHMGR_NOTARY_PROFILE:?set PATCHMGR_NOTARY_PROFILE or BUDDY_NOTARY_PROFILE}"
: "${PRODUCTS_DIR:?PRODUCTS_DIR is required}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=version.sh
source "$ROOT/Installer/version.sh"
VERSION="$(patchmgr_pkg_version)"

sign_one() {
  local path="$1"
  local identifier="$2"
  codesign --force --options runtime --timestamp \
    --sign "$PATCHMGR_CODESIGN_IDENTITY" \
    --identifier "$identifier" \
    "$path"
  local info
  info="$(codesign -dv --verbose=2 "$path" 2>&1)"
  printf '%s\n' "$info"
  case "$info" in *Signature=adhoc*) echo "$path: ad-hoc signature rejected; use a Developer ID"; exit 1;; esac
  case "$info" in *TeamIdentifier=not\ set*) echo "$path: TeamIdentifier not set"; exit 1;; esac
  echo "$info" | grep -E "TeamIdentifier=${PATCHMGR_TEAM_ID}" >/dev/null || {
    echo "$path: TeamIdentifier does not match ${PATCHMGR_TEAM_ID}"
    exit 1
  }
}

sign_one "$PRODUCTS_DIR/PatchMgrKit.framework" "virtualpete.patchmgr.kit"
sign_one "$PRODUCTS_DIR/PatchMgrDaemon" "virtualpete.patchmgr.daemon"
sign_one "$PRODUCTS_DIR/PatchMgrAgent" "virtualpete.patchmgr.agent"
sign_one "$PRODUCTS_DIR/PatchMgr.app" "virtualpete.patchmgr"

PATCHMGR_CODESIGN_IDENTITY="$PATCHMGR_CODESIGN_IDENTITY" \
PRODUCTS_DIR="$PRODUCTS_DIR" VERSION="$VERSION" "$ROOT/Installer/build-pkg.sh"

UNSIGNED="$ROOT/Installer/build/PatchMgr-${VERSION}.pkg"
SIGNED="$ROOT/Installer/build/PatchMgr-${VERSION}-signed.pkg"
productsign --sign "$PATCHMGR_PKG_SIGN_IDENTITY" "$UNSIGNED" "$SIGNED"
pkgutil --check-signature "$SIGNED"
xcrun notarytool submit "$SIGNED" --keychain-profile "$PATCHMGR_NOTARY_PROFILE" --wait
xcrun stapler staple "$SIGNED"
echo "Notarized and stapled $SIGNED"

VERSION="$VERSION" "$ROOT/Installer/build-uninstall-pkg.sh"
UNSIGNED_UNINSTALL="$ROOT/Installer/build/UninstallPatchMgr-${VERSION}.pkg"
SIGNED_UNINSTALL="$ROOT/Installer/build/UninstallPatchMgr-${VERSION}-signed.pkg"
productsign --sign "$PATCHMGR_PKG_SIGN_IDENTITY" "$UNSIGNED_UNINSTALL" "$SIGNED_UNINSTALL"
pkgutil --check-signature "$SIGNED_UNINSTALL"
xcrun notarytool submit "$SIGNED_UNINSTALL" --keychain-profile "$PATCHMGR_NOTARY_PROFILE" --wait
xcrun stapler staple "$SIGNED_UNINSTALL"
echo "Notarized and stapled $SIGNED_UNINSTALL"
