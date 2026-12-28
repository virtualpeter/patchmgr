#!/bin/bash
# Shared version helpers. Source this file; do not execute it.
# PATCHMGR_VERSION is git describe --tags --always --dirty, or "dev".
# VERSION / PKG_VERSION is the period-delimited integer form pkgbuild accepts.

patchmgr_git_version() {
  git -C "${ROOT:-.}" describe --tags --always --dirty 2>/dev/null || echo dev
}

patchmgr_pkg_version() {
  local describe marketing
  if [[ -n "${VERSION:-}" ]]; then
    printf '%s\n' "$VERSION"
    return
  fi
  describe="$(patchmgr_git_version)"
  marketing="$(printf '%s' "$describe" | sed -E 's/^v//;s/-.*//')"
  if [[ "$marketing" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    printf '%s\n' "$marketing"
  else
    printf '%s\n' "0.0.0"
  fi
}
