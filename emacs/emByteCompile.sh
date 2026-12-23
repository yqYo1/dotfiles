#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
exec emacs --batch -f batch-byte-compile "$SCRIPT_DIR/init.el"
