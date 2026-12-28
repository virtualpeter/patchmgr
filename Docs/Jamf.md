# Jamf deployment recipe

PatchMgr does not replace Jamf package distribution. It replaces the **install** step.

## 1. Deploy PatchMgr

1. Upload the signed, notarized `PatchMgr.pkg`.
2. Scope a policy that installs that package.
3. Deploy `Config/virtualpete.patchmgr.mobileconfig` so Login Items does not prompt and policy keys are forced.
4. To remove PatchMgr later, upload `UninstallPatchMgr.pkg` and run it from a policy. The uninstaller does not remove the configuration profile.

## 2. Stage application updates

For each software title:

1. Keep the existing package in the Jamf package store.
2. Create a policy that **caches** the package.
3. Add a script or Files and Processes payload that moves the cached package from the Waiting Room into the waiting folder as root:

```bash
#!/bin/bash
set -euo pipefail
CACHED="/Library/Application Support/JAMF/Waiting Room/${PACKAGE_NAME}"
INBOX="/Library/Application Support/PatchMgr/Inbox"
install -d -o root -g wheel -m 755 "$INBOX"
# Move, do not leave a user-writable drop folder.
mv "$CACHED" "$INBOX/${PACKAGE_NAME}"
chown root:wheel "$INBOX/${PACKAGE_NAME}"
chmod 640 "$INBOX/${PACKAGE_NAME}"
```

Do **not** run `/usr/sbin/installer` from the Jamf policy. The PatchMgr daemon stages the package, asks the console user, and installs after approval or deadline.

## 3. Trust boundary

The Inbox must remain `root:wheel` and not group- or world-writable. Any package MDM places there is eligible. The daemon rejects symlinks, non-`.pkg` names, and a waiting folder whose permissions have been loosened.

## Intune

Use the same folder contract: install `PatchMgr.pkg`, deploy the configuration profile, then use a root shell script to copy the managed package into `/Library/Application Support/PatchMgr/Inbox`.
