#!/usr/bin/env bash
# Undoes install.sh from a clone. The work is «fleet uninstall», which an install without a clone has too.
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
exec "${BASH:-bash}" "$REPO/bin/fleet" uninstall
