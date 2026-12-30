# PatchMgr

macOS 27 MDM patch manager. Jamf or Intune drops packages into a root-only waiting folder. A LaunchDaemon stages them. The console user reviews pending updates in a Liquid Glass window and can install selected items, install all, or defer until the managed deadline.

Running the app from Xcode only starts the GUI. The daemon, agent, waiting folder, and launchd jobs are installed by the product package.

## Components

- `PatchMgrDaemon` — root LaunchDaemon, owns Inbox/Staging, installs with `/usr/sbin/installer`
- `PatchMgrAgent` — per-user LaunchAgent, posts User Notifications
- `PatchMgr.app` — SwiftUI GUI that stays off the Dock; it can only list updates and send opaque IDs over XPC
- `PatchMgrKit` — shared catalog, policy, path checks, and XPC contracts

Identifiers follow the crate/buddy pattern: `virtualpete.patchmgr`, `virtualpete.patchmgr.daemon`, `virtualpete.patchmgr.agent`, `virtualpete.patchmgr.kit`.

## Prerequisites

- macOS 27
- Xcode 27
- For a fleet package: a Developer ID Application certificate, a Developer ID Installer certificate, and a `notarytool` keychain profile

`make sign` finds the first Developer ID identities in the keychain and derives the Team ID from the Application identity. Override with `PATCHMGR_CODESIGN_IDENTITY`, `PATCHMGR_PKG_SIGN_IDENTITY`, or `PATCHMGR_TEAM_ID` when you have more than one.

## Getting started

From the repo root:

```bash
make            # Release build, then installer and uninstaller packages
make install    # install that package (uses the signed package if you already ran make sign)
make uninstall  # run the uninstaller package
make test
make help
```

`make` writes products under `build/DerivedData/Build/Products/Release` and packages them with `Installer/build-pkg.sh` and `Installer/build-uninstall-pkg.sh`. `make install` runs `sudo installer` and loads the daemon and the console user's agent. `make uninstall` runs the uninstaller package.

Version comes from `git describe --tags --always --dirty`. The package version is that string with a leading `v` and any `-dirty` / commit suffix removed, because `pkgbuild --version` needs period-separated integers. With no usable tag, the package version is `0.0.0`. `make` and the Xcode **Generate Version** phase write `PatchMgr/Version.xcconfig` from the same source. `make help` prints `PATCHMGR_VERSION` and `PKG_VERSION`.

You can still open `PatchMgr/PatchMgr.xcodeproj` and build the `PatchMgr` scheme. That starts the GUI only.

## Sign and notarize

Create a notary profile once, or reuse `BUDDY_NOTARY_PROFILE`:

```bash
make help   # prints the derived PATCHMGR_TEAM_ID
xcrun notarytool store-credentials patchmgr-notary \
  --apple-id "you@example.com" \
  --team-id TEAMID \
  --password "app-specific-password"
```

Then:

```bash
make sign
sudo installer -pkg Installer/build/PatchMgr-<version>-signed.pkg -target /
```

`make sign` also produces `Installer/build/UninstallPatchMgr-<version>-signed.pkg`.

## What the package installs

The package payload is:

| Path | What it is |
| --- | --- |
| `/Applications/PatchMgr.app` | GUI |
| `/Library/Application Support/PatchMgr/bin/PatchMgrDaemon` | root daemon |
| `/Library/Application Support/PatchMgr/bin/PatchMgrAgent` | user agent |
| `/Library/Application Support/PatchMgr/Frameworks/PatchMgrKit.framework` | shared framework for daemon and agent |
| `/Library/Application Support/PatchMgr/Inbox` | MDM drop folder |
| `/Library/Application Support/PatchMgr/Staging` | hashed packages waiting to install |
| `/Library/Application Support/PatchMgr/Quarantine` | rejected files |
| `/Library/Application Support/PatchMgr/State` | catalog and install lock |
| `/Library/LaunchDaemons/virtualpete.patchmgr.daemon.plist` | starts the daemon |
| `/Library/LaunchAgents/virtualpete.patchmgr.agent.plist` | starts the agent in Aqua sessions |

## After install

The package postinstall script creates the root-only support directories, loads the daemon, and loads the agent for the current console user.

```bash
sudo launchctl print system/virtualpete.patchmgr.daemon
launchctl print gui/$(id -u)/virtualpete.patchmgr.agent
ls -ld "/Library/Application Support/PatchMgr/Inbox"
```

Open `/Applications/PatchMgr.app` or click the menu extra. The review window stays off the Dock. After a successful deferral, or after an install finishes with no remaining updates, the window closes and the menu extra stays available. Reopen the window from the menu extra. If the daemon is not running, the window says updates cannot be applied.

## Uninstall

```bash
make uninstall
```

Or install the uninstaller package directly:

```bash
sudo installer -pkg Installer/build/UninstallPatchMgr-<version>.pkg -target /
```

The uninstaller stops the daemon, agent, and GUI, then removes the app, launchd plists, `/Library/Application Support/PatchMgr`, and the package receipts. It leaves the MDM configuration profile in place.

## Deploy with MDM

1. Upload the signed, notarized package.
2. Install it with a Jamf or Intune package policy.
3. Deploy `Config/virtualpete.patchmgr.mobileconfig` so Login Items does not prompt and policy keys are forced.
4. For each software title, cache the vendor `.pkg` and run the Jamf script in `Docs/Jamf.md` with Parameter 4 set to a prefix of that package filename. The script moves the matching Waiting Room package as root into `/Library/Application Support/PatchMgr/Inbox`. Do not run `/usr/sbin/installer` from the MDM policy.

See `Docs/Jamf.md` for the drop-folder recipe.

## Security envelope

- Inbox, Staging, Quarantine, and State are root-owned and not group/other writable
- The GUI never sends filesystem paths
- XPC callers must be the console user and match the app or agent code-signing requirement
- Staged packages are SHA-256 pinned and rechecked immediately before install
