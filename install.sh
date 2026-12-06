#!/usr/bin/env bash
# Installs fleet for the current user: links bin/fleet into ~/.local/bin and makes ~/.ssh/config
# include the node files. Safe to re-run; it never overwrites a different file.
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="$HOME/.local/bin"
SSH_CONFIG="$HOME/.ssh/config"
INCLUDE_LINE="Include config.d/fleet-*"

mkdir -p "$BIN_DIR" "$HOME/.ssh/config.d" "$HOME/.ssh/cm"
chmod 700 "$HOME/.ssh" "$HOME/.ssh/config.d" "$HOME/.ssh/cm"

dest="$BIN_DIR/fleet"
if [[ -L "$dest" && "$(readlink "$dest")" == "$REPO/bin/fleet" ]]; then
  echo "ok        $dest"
elif [[ -e "$dest" || -L "$dest" ]]; then
  echo "install: $dest already exists and is not this repo's fleet; move it away and re-run." >&2
  exit 1
else
  ln -s "$REPO/bin/fleet" "$dest"
  echo "linked    $dest -> $REPO/bin/fleet"
fi

# Include must come before any Host block to apply everywhere. Writing through cat keeps a symlinked config intact.
if [[ -f "$SSH_CONFIG" ]] && grep -qxF "$INCLUDE_LINE" "$SSH_CONFIG"; then
  echo "ok        $SSH_CONFIG includes fleet nodes"
else
  tmp="$(mktemp)"
  { echo "$INCLUDE_LINE"; [[ -f "$SSH_CONFIG" ]] && cat "$SSH_CONFIG"; } > "$tmp"
  cat "$tmp" > "$SSH_CONFIG"
  rm -f "$tmp"
  chmod 600 "$SSH_CONFIG"
  echo "updated   $SSH_CONFIG (added: $INCLUDE_LINE)"
fi

case ":$PATH:" in *":$BIN_DIR:"*) ;; *) echo "note: add $BIN_DIR to your PATH";; esac
