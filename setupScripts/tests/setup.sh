#!/usr/bin/env bash
set -euo pipefail
# Linux regression for setup.sh + git-hook/post-merge using only isolated
# scratch repositories, fake nix/rustup/curl, and no network or real switch.
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[[ -f "$ROOT/setupScripts/setup.sh" && -f "$ROOT/git-hook/post-merge" ]] || {
  echo "FAIL: fixture sources missing under $ROOT" >&2; exit 2
}
BASH_BIN="$(command -v bash)"
GIT_BIN="$(command -v git)"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_CONFIG_COUNT
SCRATCH="${SHELL_TEST_SCRATCH:-$ROOT/target/tmp/setup-test}"
mkdir -p -- "$SCRATCH"
RUN="$(mktemp -d -- "$SCRATCH/run.XXXXXXXX")"
RUN="$(cd -- "$RUN" && pwd)"
trap 'rm -rf -- "$RUN"' EXIT
export HOME="$RUN/home" XDG_CONFIG_HOME="$RUN/home/.config" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
mkdir -p -- "$HOME" "$RUN/tmp"
printf 'target=%s scratch=%s bash=%s git=%s\n' "$ROOT" "$RUN" "$BASH_BIN" "$GIT_BIN"
BIN="$RUN/bin"
mkdir -p -- "$BIN"
cat >"$BIN/fake" <<'EOF'
#!/bin/sh
name=${0##*/}
printf '%s %s\n' "$name" "$*" >>"$FAKE_LOG"
case $name in
  nix) exit "${FAKE_NIX_RC:-0}" ;;
  rustup) exit 0 ;;
  *) exit 99 ;;
esac
EOF
chmod +x -- "$BIN/fake"
for cmd in nix rustup curl; do ln -s fake "$BIN/$cmd"; done
checks=0
fails=0
setup_rc=0
assert() {
  local d="$1"; shift
  checks=$((checks + 1))
  if "$@" >>"$RUN/last.log" 2>&1; then printf 'ok %s - %s\n' "$checks" "$d"; else
    printf 'FAIL %s - %s\n' "$checks" "$d" >&2
    fails=$((fails + 1))
  fi
}
snap() { (cd -- "$1" && find . -exec stat -c '%F %a %s %N' {} + -type f -exec sha256sum {} + | sort); }
no_file() { [[ ! -e "$1" && ! -L "$1" ]]; }
link_to() { [[ -L "$1" && "$1" -ef "$2" ]]; }
same_snap() { [[ "$(snap "$1")" == "$2" ]]; }
no_curl() { ! grep -q '^curl ' "$RUN/fake.log"; }
populate() {
  mkdir -p -- "$1/setupScripts" "$1/git-hook" "$1/emacs"
  cp -- "$ROOT/setupScripts/setup.sh" "$1/setupScripts/setup.sh"
  cp -- "$ROOT/git-hook/post-merge" "$1/git-hook/post-merge"
  cat >"$1/git-hook/run-setup.sh" <<'EOF'
#!/bin/sh
echo dispatched >>"$HOOK_MARKER"
EOF
  chmod +x -- "$1/setupScripts/setup.sh" "$1/git-hook/post-merge" "$1/git-hook/run-setup.sh"
  printf 'fixture\n' >"$1/emacs/init.el"
}
make_repo() {
  populate "$1"
  git init -q -b main -- "$1"
}
run_setup() {
  mkdir -p -- "$2" "$RUN/tmp"
  : >>"$RUN/fake.log"
  setup_rc=0
  (
    cd -- "$1" || exit 2
    env -i PATH="$BIN:$(dirname -- "$GIT_BIN"):/usr/bin:/bin" HOME="$2" XDG_CONFIG_HOME="$2/.config" \
      GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null TMPDIR="$RUN/tmp" \
      FAKE_LOG="$RUN/fake.log" FAKE_NIX_RC="$3" "$BASH_BIN" "$1/setupScripts/setup.sh"
  ) >>"$RUN/last.log" 2>&1 || setup_rc=$?
}
# Shared hooksPath (empty, then existing foreign hook): never modified.
base="$RUN/a with spaces"
shared="$RUN/shared hooks"
repo="$base/dot files"
other="$base/other repo"
home="$RUN/home shared"
mkdir -p -- "$shared"
make_repo "$repo"
git init -q -b main -- "$other"
git -C "$repo" config core.hooksPath "$shared"
git -C "$other" config core.hooksPath "$shared"
before="$(snap "$shared")"
run_setup "$repo" "$home" 0
assert "shared empty: setup succeeds" test "$setup_rc" -eq 0
assert "shared empty: unmodified on success" same_snap "$shared" "$before"
assert "shared empty: no hook installed" no_file "$shared/post-merge"
run_setup "$repo" "$home" 42
assert "shared empty: switch failure rc42 propagates" test "$setup_rc" -eq 42
assert "shared empty: unmodified on failure" same_snap "$shared" "$before"
printf '#!/bin/sh\necho foreign\n' >"$shared/post-merge"
chmod +x -- "$shared/post-merge"
before="$(snap "$shared")"
run_setup "$repo" "$home" 0
assert "shared existing: setup succeeds" test "$setup_rc" -eq 0
assert "shared existing: unmodified on success" same_snap "$shared" "$before"
: >"$RUN/fake.log"
run_setup "$repo" "$home" 42
assert "shared existing: switch failure rc42 propagates" test "$setup_rc" -eq 42
assert "shared existing: unmodified on failure" same_snap "$shared" "$before"
assert "fake nix switch invoked" grep -q 'nix run .#switch' "$RUN/fake.log"
assert "curl never called" no_curl
# Main checkout: persistent emacs link, idempotent, refuses existing path.
assert "main: emacs.d links to checkout" link_to "$home/.emacs.d" "$repo/emacs"
run_setup "$repo" "$home" 0
assert "main: rerun succeeds" test "$setup_rc" -eq 0
assert "main: link persists after rerun" link_to "$home/.emacs.d" "$repo/emacs"
home2="$RUN/home refusal"
mkdir -p -- "$home2/.emacs.d"
printf 'keep\n' >"$home2/.emacs.d/keep.txt"
run_setup "$repo" "$home2" 0
assert "main: existing emacs.d refused rc1" test "$setup_rc" -eq 1
assert "main: existing emacs.d preserved" test -f "$home2/.emacs.d/keep.txt"
ln -s missing "$RUN/home/.emacs.d"
run_setup "$repo" "$RUN/home" 0
assert "main: dangling symlink refused" test "$setup_rc" -eq 1
assert "main: dangling symlink preserved" test "$(readlink "$RUN/home/.emacs.d")" = missing
# Private default hooks dir: no hook installed.
repo2="$RUN/b private/repo"
home3="$RUN/home private"
make_repo "$repo2"
run_setup "$repo2" "$home3" 0
assert "private: setup succeeds" test "$setup_rc" -eq 0
hd="$(git -C "$repo2" rev-parse --path-format=absolute --git-path hooks)"
assert "private: no hook in default hooks dir" no_file "$hd/post-merge"
assert "private: emacs.d linked" link_to "$home3/.emacs.d" "$repo2/emacs"
run_setup "$repo2" "$home3" 42
assert "private: switch failure rc42 propagates" test "$setup_rc" -eq 42
assert "private: no hook after failure" no_file "$hd/post-merge"
# Linked worktree (orphan, no history): no persistent link, rerunnable.
main4="$RUN/c main/repo"
linked="$RUN/c main/linked wt"
home4="$RUN/home linked"
make_repo "$main4"
git -C "$main4" worktree add -q --orphan -b linked -- "$linked"
populate "$linked"
run_setup "$linked" "$home4" 0
assert "linked: setup succeeds" test "$setup_rc" -eq 0
assert "linked: no persistent emacs.d" no_file "$home4/.emacs.d"
run_setup "$linked" "$home4" 0
assert "linked: rerun succeeds" test "$setup_rc" -eq 0
assert "linked: still no persistent emacs.d" no_file "$home4/.emacs.d"
hd="$(git -C "$linked" rev-parse --path-format=absolute --git-path hooks)"
assert "linked: no hook in hooks dir" no_file "$hd/post-merge"
git -C "$linked" config core.hooksPath "$shared"
run_setup "$linked" "$home4" 42
assert "linked: switch failure rc42 propagates" test "$setup_rc" -eq 42
assert "linked: no link after failure" no_file "$home4/.emacs.d"
assert "linked: existing shared hook unchanged" same_snap "$shared" "$before"
# Linux post-merge hook must be a no-op (spaces-safe, no dispatch).
repo5="$RUN/dispatch repo"
make_repo "$repo5"
: >"$RUN/hook.marker"
if (cd -- "$repo5" && HOOK_MARKER="$RUN/hook.marker" "$BASH_BIN" ./git-hook/post-merge >>"$RUN/last.log" 2>&1); then hook_rc=0; else hook_rc=$?; fi
assert "linux hook: exits 0" test "$hook_rc" -eq 0
assert "linux hook: does not dispatch" test ! -s "$RUN/hook.marker"
printf 'checks=%s fails=%s scratch=%s\n' "$checks" "$fails" "$RUN"
test "$fails" -eq 0
