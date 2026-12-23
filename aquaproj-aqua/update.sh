#!/bin/env bash
set -euo pipefail

: "${AQUA_GLOBAL_CONFIG:?Set AQUA_GLOBAL_CONFIG to the Aqua config file}"
GITHUB_TOKEN="$(gh auth token)"
export GITHUB_TOKEN
if [ -z "$GITHUB_TOKEN" ]; then
  echo "error: gh auth token returned an empty token" >&2
  exit 1
fi

AQUA_DIR="$(dirname -- "$AQUA_GLOBAL_CONFIG")"
cd -- "$AQUA_DIR"

# Fail fast on the first failing aqua command; never overwrite its status.
aqua i -a 2>&1 | tee -a log.txt
aqua upa 2>&1 | tee -a log.txt
