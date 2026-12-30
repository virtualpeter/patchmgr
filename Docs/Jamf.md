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
3. Add this script to the policy, set to run after the package is cached. Set Parameter 4 to a prefix of the cached package filename, for example `GoogleChrome` for `GoogleChrome-131.0.6778.86.pkg`:

```bash
#!/bin/bash
set -euo pipefail

PREFIX="${4:-}"
WAITING_ROOM="/Library/Application Support/JAMF/Waiting Room"
INBOX="/Library/Application Support/PatchMgr/Inbox"

if [[ -z "$PREFIX" ]]; then
  echo "Parameter 4 must be a prefix of the cached package filename." >&2
  exit 1
fi
if [[ "$PREFIX" == *"/"* || "$PREFIX" == *$'\n'* || "$PREFIX" == "." || "$PREFIX" == ".." ]]; then
  echo "Parameter 4 must be a filename prefix, not a path." >&2
  exit 1
fi

install -d -o root -g wheel -m 755 "$INBOX"

shopt -s nullglob
matches=()
for candidate in "$WAITING_ROOM"/"$PREFIX"*; do
  name="$(basename "$candidate")"
  [[ "$name" == *.pkg || "$name" == *.PKG ]] || continue
  matches+=("$candidate")
done

if [[ ${#matches[@]} -eq 0 ]]; then
  echo "No cached .pkg in the Waiting Room matches prefix: $PREFIX" >&2
  exit 1
fi
if [[ ${#matches[@]} -gt 1 ]]; then
  echo "Multiple cached packages match prefix $PREFIX:" >&2
  printf '  %s\n' "${matches[@]}" >&2
  exit 1
fi

CACHED="${matches[0]}"
NAME="$(basename "$CACHED")"
if [[ -L "$CACHED" || ! -f "$CACHED" ]]; then
  echo "Cached package is not a regular file: $CACHED" >&2
  exit 1
fi

# Move, do not leave a user-writable drop folder.
mv "$CACHED" "$INBOX/$NAME"
chown root:wheel "$INBOX/$NAME"
chmod 640 "$INBOX/$NAME"
```

The script fails if Parameter 4 is empty, if nothing matches, or if more than one Waiting Room package matches.

Do **not** run `/usr/sbin/installer` from the Jamf policy. The PatchMgr daemon stages the package, asks the console user, and installs after approval or deadline.

## 3. Trust boundary

The Inbox must remain `root:wheel` and not group- or world-writable. Any package MDM places there is eligible. The daemon rejects symlinks, non-`.pkg` names, and a waiting folder whose permissions have been loosened.

## Intune

Use the same folder contract: install `PatchMgr.pkg`, deploy the configuration profile, then use a root shell script to copy the managed package into `/Library/Application Support/PatchMgr/Inbox`.
