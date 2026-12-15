#!/bin/sh
# Publish the current DSH Web launch token to a 0600 file; Traefik never sees it.
set -eu

UNIT="${DSH_UNIT:-dsh-web.service}"
OUT="${DSH_TOKEN_FILE:-${DSH_HOME:-$HOME/.dsh}/web-token}"
umask 077

mkdir -p "$(dirname "$OUT")"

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
  if [ -f "$OUT" ] && [ "$(cat "$OUT" 2>/dev/null || true)" = "$token" ]; then
    chmod 600 "$OUT"
    return 0
  fi
  printf '%s\n' "$token" > "$OUT.tmp"
  mv "$OUT.tmp" "$OUT"
}

# A watcher can start after DSH has already printed the token. Replay the
# whole current invocation so a token printed long before the watcher started
# is still found; the invocation filter keeps tokens from older runs out.
# Without an invocation (the unit never started) there is nothing to replay:
# following new lines below is enough.
INV=""
for _ in 1 2 3 4 5; do
  INV=$(systemctl --user show -p InvocationID --value "$UNIT" 2>/dev/null || true)
  [ -n "$INV" ] && break
  sleep 1
done
if [ -n "$INV" ]; then
  TOKEN=$(journalctl --user -u "$UNIT" _SYSTEMD_INVOCATION_ID="$INV" \
    -o cat --no-pager 2>/dev/null | extract || true)
  if [ -n "${TOKEN:-}" ]; then
    write_token "$TOKEN"
  fi
fi

# Follow with a small overlap so a token printed between the replay and the
# follow does not fall into the gap; write_token deduplicates repeats.
if [ -n "$INV" ]; then
  exec journalctl --user -u "$UNIT" _SYSTEMD_INVOCATION_ID="$INV" \
    -f -n 100 -o cat --no-pager |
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
fi

exec journalctl --user -u "$UNIT" -f -n 0 -o cat --no-pager |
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
