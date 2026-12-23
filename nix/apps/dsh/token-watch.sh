#!/bin/sh
# Publish the current DSH Web launch token to a 0600 file; Traefik never sees it.
set -eu

UNIT="${DSH_UNIT:-dsh-web.service}"
OUT="${DSH_TOKEN_FILE:-${DSH_HOME:-$HOME/.dsh}/web-token}"
umask 077

"${DSH_TOKEN_GUARD:?}" "$OUT"
mkdir -p -- "$(dirname -- "$OUT")"

extract() {
  sed -n 's/.*dsh web: .*[?&]token=\([A-Za-z0-9._~-][A-Za-z0-9._~-]*\)[[:space:]]*$/\1/p' | tail -n 1
}

valid() {
  case "$1" in
    "" | *[!A-Za-z0-9._~-]*) return 1 ;;
  esac
  return 0
}

write_token() {
  token="$1"
  valid "$token" || return 0
  # Links may change while following the journal. Never chmod an existing file.
  "$DSH_TOKEN_GUARD" "$OUT"
  tmp=$(mktemp -- "$OUT.tmp.XXXXXX")
  trap 'rm -f -- "$tmp"' EXIT
  printf '%s\n' "$token" > "$tmp"
  "$DSH_TOKEN_GUARD" "$OUT"
  mv -T -- "$tmp" "$OUT"
  trap - EXIT
}

# Replay early entries and follow in one subscription, scoped to this launch.
until INV=$(systemctl --user show -p InvocationID --value "$UNIT" 2>/dev/null) && [ -n "$INV" ]; do
  sleep 1
done

exec journalctl --user -u "$UNIT" _SYSTEMD_INVOCATION_ID="$INV" \
  --follow --no-tail -o cat --no-pager |
  while IFS= read -r line; do
    case "$line" in
      *"dsh web:"*"token="*)
        TOKEN=$(printf '%s\n' "$line" | extract)
        if [ -n "${TOKEN:-}" ]; then
          write_token "$TOKEN"
        fi
        ;;
    esac
  done
