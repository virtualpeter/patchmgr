# PatchMgr build, package, and install.
#
#   make            Release build and unsigned package
#   make install    install that package (or the signed one, if it exists)
#   make test
#   make sign       Developer ID sign, notarize, and staple
#   make clean
#
# Identity defaults to the first valid Developer ID from the keychain.
# Team ID is parsed from that identity. Override with PATCHMGR_CODESIGN_IDENTITY,
# PATCHMGR_PKG_SIGN_IDENTITY, or PATCHMGR_TEAM_ID.
#
# Version from git (tag or short hash). pkgbuild needs period-delimited integers.

PROJECT       := PatchMgr/PatchMgr.xcodeproj
SCHEME        := PatchMgr
CONFIGURATION ?= Release
DESTINATION   ?= platform=macOS,arch=arm64

PATCHMGR_VERSION := $(shell git describe --tags --always --dirty 2>/dev/null || echo dev)
PKG_VERSION ?= $(shell v=$$(printf '%s' "$(PATCHMGR_VERSION)" | sed -E 's/^v//;s/-.*//'); if printf '%s' "$$v" | grep -Eq '^[0-9]+(\.[0-9]+)*$$'; then printf '%s\n' "$$v"; else printf '%s\n' "0.0.0"; fi)

ifeq ($(PATCHMGR_CODESIGN_IDENTITY),)
PATCHMGR_CODESIGN_IDENTITY := $(shell security find-identity -v -p codesigning 2>/dev/null | awk -F '"' '/Developer ID Application/ { print $$2; exit }')
endif
ifeq ($(PATCHMGR_PKG_SIGN_IDENTITY),)
PATCHMGR_PKG_SIGN_IDENTITY := $(shell security find-identity -v 2>/dev/null | awk -F '"' '/Developer ID Installer/ { print $$2; exit }')
endif
ifeq ($(PATCHMGR_TEAM_ID),)
PATCHMGR_TEAM_ID := $(shell printf '%s' "$(PATCHMGR_CODESIGN_IDENTITY)" | sed -nE 's/.*\(([A-Z0-9]+)\)$$/\1/p')
endif
PATCHMGR_APP_IDENTIFIER ?= virtualpete.patchmgr
PATCHMGR_DAEMON_IDENTIFIER ?= virtualpete.patchmgr.daemon
PATCHMGR_AGENT_IDENTIFIER ?= virtualpete.patchmgr.agent
PATCHMGR_KIT_IDENTIFIER ?= virtualpete.patchmgr.kit
# Notary profile: PATCHMGR_NOTARY_PROFILE, else BUDDY_NOTARY_PROFILE.
ifeq ($(PATCHMGR_NOTARY_PROFILE),)
PATCHMGR_NOTARY_PROFILE := $(BUDDY_NOTARY_PROFILE)
endif

DERIVED_DATA := $(CURDIR)/build/DerivedData
PRODUCTS_DIR := $(DERIVED_DATA)/Build/Products/$(CONFIGURATION)
PKG          := $(CURDIR)/Installer/build/PatchMgr-$(PKG_VERSION).pkg
SIGNED_PKG   := $(CURDIR)/Installer/build/PatchMgr-$(PKG_VERSION)-signed.pkg
UNINSTALL_PKG := $(CURDIR)/Installer/build/UninstallPatchMgr-$(PKG_VERSION).pkg
SIGNED_UNINSTALL_PKG := $(CURDIR)/Installer/build/UninstallPatchMgr-$(PKG_VERSION)-signed.pkg

XCODEBUILD := xcodebuild \
	-project "$(PROJECT)" \
	-scheme "$(SCHEME)" \
	-destination '$(DESTINATION)' \
	-derivedDataPath "$(DERIVED_DATA)" \
	$(if $(PATCHMGR_TEAM_ID),DEVELOPMENT_TEAM="$(PATCHMGR_TEAM_ID)",)

.PHONY: all build test pkg uninstall-pkg sign install uninstall clean help version

all: pkg

help:
	@echo "make            Release build and unsigned installer and uninstaller packages"
	@echo "make install    install the signed package if present, otherwise build and install the unsigned one"
	@echo "make uninstall  run the uninstaller package"
	@echo "make test       run the test plan"
	@echo "make sign       sign, notarize, and staple the installer and uninstaller"
	@echo "make clean      remove build/ and Installer/build/"
	@echo ""
	@echo "version: PATCHMGR_VERSION=$(PATCHMGR_VERSION) PKG_VERSION=$(PKG_VERSION)"
	@echo "sign: PATCHMGR_CODESIGN_IDENTITY defaults to the first Developer ID Application identity"
	@echo "sign: PATCHMGR_PKG_SIGN_IDENTITY defaults to the first Developer ID Installer identity"
	@echo "sign: PATCHMGR_TEAM_ID=$(PATCHMGR_TEAM_ID) (derived from the Developer ID identity)"
	@echo "sign: PATCHMGR_NOTARY_PROFILE=<notarytool keychain profile> (falls back to BUDDY_NOTARY_PROFILE)"

version:
	./scripts/gen-patchmgr-version.sh

build: version
	$(XCODEBUILD) -configuration "$(CONFIGURATION)" build

test: version
	$(XCODEBUILD) -configuration Debug test

pkg: build
	PRODUCTS_DIR="$(PRODUCTS_DIR)" VERSION="$(PKG_VERSION)" ./Installer/build-pkg.sh
	VERSION="$(PKG_VERSION)" ./Installer/build-uninstall-pkg.sh

uninstall-pkg:
	VERSION="$(PKG_VERSION)" ./Installer/build-uninstall-pkg.sh

sign: build
	@test -n "$(PATCHMGR_CODESIGN_IDENTITY)" || { echo "no Developer ID Application identity found; set PATCHMGR_CODESIGN_IDENTITY or install a Developer ID"; exit 1; }
	@test -n "$(PATCHMGR_PKG_SIGN_IDENTITY)" || { echo "no Developer ID Installer identity found; set PATCHMGR_PKG_SIGN_IDENTITY or install a Developer ID Installer certificate"; exit 1; }
	@test -n "$(PATCHMGR_TEAM_ID)" || { echo "could not derive Team ID from $(PATCHMGR_CODESIGN_IDENTITY)"; exit 1; }
	@test -n "$(PATCHMGR_NOTARY_PROFILE)" || { echo "set PATCHMGR_NOTARY_PROFILE=<notarytool keychain profile>"; exit 1; }
	@echo "Signing with $(PATCHMGR_CODESIGN_IDENTITY) team $(PATCHMGR_TEAM_ID)"
	PATCHMGR_CODESIGN_IDENTITY="$(PATCHMGR_CODESIGN_IDENTITY)" \
	PATCHMGR_PKG_SIGN_IDENTITY="$(PATCHMGR_PKG_SIGN_IDENTITY)" \
	PATCHMGR_TEAM_ID="$(PATCHMGR_TEAM_ID)" \
	PATCHMGR_NOTARY_PROFILE="$(PATCHMGR_NOTARY_PROFILE)" \
	PRODUCTS_DIR="$(PRODUCTS_DIR)" \
	VERSION="$(PKG_VERSION)" \
		./Installer/notarize.sh

uninstall:
	@if [ -f "$(SIGNED_UNINSTALL_PKG)" ]; then \
		echo "Uninstalling with $(SIGNED_UNINSTALL_PKG)"; \
		sudo installer -pkg "$(SIGNED_UNINSTALL_PKG)" -target /; \
	else \
		$(MAKE) uninstall-pkg; \
		echo "Uninstalling with $(UNINSTALL_PKG)"; \
		sudo installer -pkg "$(UNINSTALL_PKG)" -target /; \
	fi

install:
	@if [ -f "$(SIGNED_PKG)" ]; then \
		echo "Installing $(SIGNED_PKG)"; \
		sudo installer -pkg "$(SIGNED_PKG)" -target /; \
	else \
		$(MAKE) pkg; \
		echo "Installing $(PKG)"; \
		sudo installer -pkg "$(PKG)" -target /; \
	fi

clean:
	rm -rf "$(CURDIR)/build" "$(CURDIR)/Installer/build"
