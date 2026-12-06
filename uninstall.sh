#!/usr/bin/env bash
# Undoes install.sh: removes the ~/.local/bin/fleet link and the Include line from ~/.ssh/config. It keeps the
# node files and the fleet key, which hold your nodes and your access to them, and says where they are.
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
SSH_CONFIG="$HOME/.ssh/config"
INCLUDE_LINE="Include config.d/fleet-*"

dest="$HOME/.local/bin/fleet"
if [[ -L "$dest" && "$(readlink "$dest")" == "$REPO/bin/fleet" ]]; then
  rm -f -- "$dest"
  echo "removed   $dest"
elif [[ -e "$dest" || -L "$dest" ]]; then
  echo "kept      $dest: it is not this repo's fleet" >&2
else
  echo "ok        $dest was not there"
fi

# Writing through cat keeps a symlinked config intact; only the exact line install.sh added goes.
if [[ -f "$SSH_CONFIG" ]] && grep -qxF "$INCLUDE_LINE" "$SSH_CONFIG"; then
  tmp="$(mktemp)"
  grep -vxF "$INCLUDE_LINE" "$SSH_CONFIG" > "$tmp" || true
  cat "$tmp" > "$SSH_CONFIG"
  rm -f "$tmp"
  echo "updated   $SSH_CONFIG (removed: $INCLUDE_LINE)"
else
  echo "ok        $SSH_CONFIG did not include fleet nodes"
fi

shopt -s nullglob
nodes=("$HOME/.ssh/config.d"/fleet-*)
key="${FLEET_KEY:-$HOME/.ssh/id_ed25519_fleet}"
if [[ ${#nodes[@]} -gt 0 || -f "$key" ]]; then
  echo
  echo "Kept, delete them yourself if you no longer need them:"
  [[ ${#nodes[@]} -gt 0 ]] && echo "  ${#nodes[@]} node file(s): $HOME/.ssh/config.d/fleet-*"
  [[ -f "$key" ]] && echo "  the fleet key: $key and $key.pub (still authorized on your nodes)"
fi
true
