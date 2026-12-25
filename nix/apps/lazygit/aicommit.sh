#!/usr/bin/env bash
# Select by index. Only Git and jq read the message; never run it as shell code.
set -euo pipefail
fail() { printf 'lazygit aicommit: %s\n' "$1" >&2; exit 1; }
case "${1-}" in quick | edit) mode=$1 ;; *) fail "usage: $0 quick|edit" ;; esac
workdir="$(mktemp -d)" || fail "could not create temporary directory"
trap 'rm -rf -- "$workdir"' EXIT
raw="$workdir/raw.jsonl" cand="$workdir/candidates.json" filt="$workdir/render.jq"
cat >"$filt" <<'JQ'
def render: [.subject,
  (if (.body | length) > 0 then .body else empty end),
  (if ((.footer // "") | length) > 0 then .footer else empty end)] | join("\n\n");
.[$i] | render
JQ
gen=()
if [ "$mode" = edit ]; then gen=(-i); fi
gen_status=0
aicommit2 "${gen[@]}" --output json >"$raw" || gen_status=$?
[ "$gen_status" -eq 0 ] || fail "aicommit2 failed (exit $gen_status); nothing committed"
# One pass over the NDJSON (or a single JSON array): validate every candidate
# (nonblank newline-free subject, string body, optional string footer;
# other/metadata keys dropped) and write the normalized array.
jq -s -c '
(if length == 1 and (.[0] | type == "array") then .[0] else . end) as $c
| if ($c | type != "array" or length == 0 or any($c[];
      type != "object"
      or has("error")
      or (.subject | type != "string" or (test("\\S") | not) or test("[\\r\\n\\x00]"))
      or (.body | type != "string" or test("\\x00"))
      or (.footer != null and (.footer | type != "string" or test("\\x00")))))
  then error("invalid aicommit2 output")
  else [$c[] | {subject: .subject, body: .body, footer: (.footer // "")}] end' \
  "$raw" >"$cand" 2>/dev/null || fail "aicommit2 output failed validation; nothing committed"
export AICOMMIT_CANDIDATES="$cand" AICOMMIT_FILTER="$filt"
jq -r 'to_entries[] | "\(.key)\t\(.value.subject | gsub("\t"; " "))"' "$cand" >"$workdir/picker.tsv" \
  || fail "could not build candidate list"
# fzf quotes {1}; its preview shell, not this shell, must expand both paths.
# shellcheck disable=SC2016
preview_cmd='jq -r --argjson i {1} -f "$AICOMMIT_FILTER" "$AICOMMIT_CANDIDATES"'
fzf_status=0
selected="$(fzf --prompt="AI commit> " --header="Select a message" --height=100% --layout=reverse \
  --no-multi --info=inline --delimiter=$'\t' --with-nth=2.. --preview-window="right:60%:wrap" \
  --preview "$preview_cmd" <"$workdir/picker.tsv")" || fzf_status=$?
case "$fzf_status" in
  0) ;;
  1) printf 'lazygit aicommit: no candidate matched; nothing committed\n' >&2; exit 1 ;;
  130) printf 'lazygit aicommit: selection cancelled; nothing committed\n' >&2; exit 130 ;;
  *) printf 'lazygit aicommit: candidate selection failed (fzf exit %s); nothing committed\n' "$fzf_status" >&2; exit "$fzf_status" ;;
esac
[ -n "$selected" ] || fail "empty candidate selection; nothing committed"
index="${selected%%$'\t'*}"
case "$index" in '' | *[!0-9]*) fail "invalid candidate index" ;; esac
[ "$index" -lt "$(jq 'length' "$cand")" ] || fail "candidate index out of range"
jq -r --argjson i "$index" -f "$filt" "$cand" >"$workdir/message.txt" \
  || fail "could not render commit message"
[ -s "$workdir/message.txt" ] || fail "empty commit message; nothing committed"
commit_args=(-F "$workdir/message.txt")
if [ "$mode" = edit ]; then commit_args=(-e "${commit_args[@]}"); fi
git commit "${commit_args[@]}" || fail "git commit failed"
