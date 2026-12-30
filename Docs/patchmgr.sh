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
