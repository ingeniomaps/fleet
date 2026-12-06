#!/usr/bin/env bash
# Installs fleet for the current user and makes ~/.ssh/config include the node files. Safe to re-run; it never
# overwrites a file that is not fleet.
#
#   from a clone   ./install.sh    links the clone's bin/fleet into ~/.local/bin
#   without one    curl -fsSL https://github.com/ingeniomaps/fleet/releases/latest/download/install.sh | bash
#                  downloads the released fleet, checks its sha256 and copies it into ~/.local/bin
#
# FLEET_VERSION=0.2.0 installs that release instead of the latest one.
set -euo pipefail

BIN_DIR="$HOME/.local/bin"
SSH_CONFIG="$HOME/.ssh/config"
INCLUDE_LINE="Include config.d/fleet-*"
RELEASES="https://github.com/ingeniomaps/fleet/releases"
# The second line of bin/fleet: what tells a fleet copy from any other file called fleet.
MARK="# fleet: drive your worker machines"
TMP=""

fail() { echo "install: $1" >&2; exit 1; }

release_url() {
  if [[ -n "${FLEET_RELEASE_URL:-}" ]]; then echo "${FLEET_RELEASE_URL%/}"
  elif [[ -n "${FLEET_VERSION:-}" ]]; then echo "$RELEASES/download/v${FLEET_VERSION#v}"
  else echo "$RELEASES/latest/download"; fi
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'
}

link_clone() {
  local repo="$1" dest="$BIN_DIR/fleet"
  if [[ -L "$dest" && "$(readlink "$dest")" == "$repo/bin/fleet" ]]; then
    echo "ok        $dest"
  elif [[ -e "$dest" || -L "$dest" ]]; then
    fail "$dest already exists and is not this repo's fleet; move it away and re-run."
  else
    ln -s "$repo/bin/fleet" "$dest"
    echo "linked    $dest -> $repo/bin/fleet"
  fi
}

cleanup() {
  [[ -n "$TMP" ]] || return 0
  rm -f -- "$TMP/fleet" "$TMP/fleet.sha256"
  rmdir -- "$TMP" 2>/dev/null || true
}

install_release() {
  local dest="$BIN_DIR/fleet" url want got link=""
  # A link is what installing from a clone leaves. Replacing it is safe when it points at a fleet or at nothing:
  # the move below swaps the link itself, never the file it points to.
  if [[ -L "$dest" ]]; then
    link="$(readlink "$dest")"
    if [[ -e "$dest" ]] && ! grep -qsF "$MARK" "$dest"; then
      fail "$dest is a link to $link, which is not fleet; remove the link (rm $dest) and re-run."
    fi
  elif [[ -e "$dest" ]] && ! grep -qF "$MARK" "$dest"; then
    fail "$dest already exists and is not fleet; move it away and re-run."
  fi
  command -v curl >/dev/null 2>&1 || fail "curl is needed to download fleet."

  url="$(release_url)"
  TMP="$(mktemp -d)"
  trap cleanup EXIT
  curl -fsSL "$url/fleet" -o "$TMP/fleet" || fail "could not download $url/fleet"
  curl -fsSL "$url/fleet.sha256" -o "$TMP/fleet.sha256" || fail "could not download $url/fleet.sha256"
  want="$(awk '{print $1; exit}' "$TMP/fleet.sha256")"
  got="$(sha256_of "$TMP/fleet")"
  [[ -n "$want" && "$want" == "$got" ]] \
    || fail "the download does not match its checksum (expected '$want', got '$got'); nothing was installed."
  grep -qF "$MARK" "$TMP/fleet" || fail "$url/fleet is not fleet; nothing was installed."

  # Written beside the destination and moved over it: a fleet that is running keeps its old file until it exits.
  cp "$TMP/fleet" "$dest.new"
  chmod 755 "$dest.new"
  mv -f "$dest.new" "$dest"
  echo "installed $dest ($(bash "$dest" --version))"
  [[ -z "$link" ]] || echo "replaced  the link to $link, which was left as it is"
}

include_nodes() {
  # Include must come before any Host block to apply everywhere. Writing through cat keeps a symlinked config intact.
  if [[ -f "$SSH_CONFIG" ]] && grep -qxF "$INCLUDE_LINE" "$SSH_CONFIG"; then
    echo "ok        $SSH_CONFIG includes fleet nodes"
  else
    local tmp
    tmp="$(mktemp)"
    { echo "$INCLUDE_LINE"; [[ -f "$SSH_CONFIG" ]] && cat "$SSH_CONFIG"; } > "$tmp"
    cat "$tmp" > "$SSH_CONFIG"
    rm -f "$tmp"
    chmod 600 "$SSH_CONFIG"
    echo "updated   $SSH_CONFIG (added: $INCLUDE_LINE)"
  fi
}

main() {
  mkdir -p "$BIN_DIR" "$HOME/.ssh/config.d" "$HOME/.ssh/cm"
  chmod 700 "$HOME/.ssh" "$HOME/.ssh/config.d" "$HOME/.ssh/cm"

  # Piped into bash there is no script file, and a downloaded install.sh has no bin/fleet beside it.
  local src="${BASH_SOURCE[0]:-}" repo=""
  [[ -n "$src" && -f "$src" ]] && repo="$(cd "$(dirname "$src")" && pwd)"
  if [[ -n "$repo" && -f "$repo/bin/fleet" ]]; then link_clone "$repo"; else install_release; fi

  include_nodes
  case ":$PATH:" in *":$BIN_DIR:"*) ;; *) echo "note: add $BIN_DIR to your PATH";; esac
}

# Called on the last line, so a download cut short runs nothing.
main
