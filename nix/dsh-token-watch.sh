#!/bin/sh
# Publish the current DSH Web launch token to a 0600 file.
# The broker reads this file; Traefik never sees the token.
set -eu

UNIT="${DSH_UNIT:-dsh-web.service}"
OUT="${DSH_TOKEN_FILE:-${DSH_HOME:-$HOME/.dsh}/web-token}"
umask 077

extract() {
  sed -n 's/.*dsh web: .*[?&]token=\([A-Za-z0-9._~-]*\).*/\1/p' | tail -n 1
}

# A watcher can start after DSH has already printed the token. Replay only the
# current systemd invocation so a token from an older run cannot win.
INV=$(systemctl --user show -p InvocationID --value "$UNIT" 2>/dev/null || true)
if [ -n "$INV" ]; then
  TOKEN=$(journalctl --user -u "$UNIT" _SYSTEMD_INVOCATION_ID="$INV" \
    -n 200 -o cat --no-pager 2>/dev/null | extract || true)
else
  TOKEN=$(journalctl --user -u "$UNIT" -n 200 -o cat --no-pager 2>/dev/null | extract || true)
fi
if [ -n "${TOKEN:-}" ]; then
  printf '%s\n' "$TOKEN" > "$OUT.tmp"
  mv "$OUT.tmp" "$OUT"
fi

# Follow only new lines after the replay.
exec journalctl --user -u "$UNIT" -f -n 0 -o cat --no-pager |
  while IFS= read -r line; do
    case "$line" in
      *"dsh web:"*"token="*)
        TOKEN=$(printf '%s\n' "$line" | extract)
        if [ -n "${TOKEN:-}" ]; then
          printf '%s\n' "$TOKEN" > "$OUT.tmp"
          mv "$OUT.tmp" "$OUT"
        fi
        ;;
    esac
  done
