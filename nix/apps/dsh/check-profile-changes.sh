# Read-only preflight for the directory replacements performed by dsh-nix.
set -euo pipefail
shopt -s nullglob dotglob
expected=$1
root=$HOME/.dsh/profiles
manifest=$HOME/.dsh/.dsh-nix-managed-profiles

block() {
  printf 'Refusing to discard DSH data. Move this path aside and retry: %s\n' "$1" >&2
  exit 1
}

check_clean() {
  local name=$1 dir="$root/$1" old changes
  [[ -d $dir && ! -L $dir && -f $dir/.dsh-nix-stamp && ! -L $dir/.dsh-nix-stamp ]] || block "$dir"
  old=$(<"$dir/.dsh-nix-stamp")
  [[ $old =~ ^/nix/store/[a-z0-9]+-dsh-profile-[^/]+$ && $old == *"-dsh-profile-$name" && -d $old && ! -L $old ]] || block "$dir"

  # Only the root cordis.yml is rewritten at boot. Accept the exact file
  # produced by DSH or the initial one, never an arbitrary replacement.
  [[ -f $dir/cordis.yml && ! -L $dir/cordis.yml ]] || block "$dir"
  cmp -s "$dir/cordis.yml" "$old/cordis.yml" || cmp -s "$dir/cordis.yml" "$expected/cordis.yml" || block "$dir"
  # Compare content, links and extra entries (not mtimes or writable bits).
  changes=$(rsync --dry-run --delete --recursive --links --specials --devices --checksum --itemize-changes \
    --exclude=/.dsh-nix-stamp --exclude=/cordis.yml -- "$old/" "$dir/") || block "$dir"
  [[ -z $changes ]] || block "$dir"
}

[[ ! -L $manifest && ( ! -e $manifest || -f $manifest ) ]] || block "$manifest"
for wanted in "$expected/stamps/"*; do
  name=${wanted##*/}
  dir=$root/$name
  stamp=$dir/.dsh-nix-stamp
  [[ ! -L $dir && ! -L $stamp ]] || block "$dir"
  # An unchanged stamp means dsh-nix leaves the entire profile alone.
  if [[ -f $stamp ]] && cmp -s "$stamp" "$wanted"; then continue; fi
  previous=$root/.$name.previous
  [[ ! -e $previous && ! -L $previous ]] || block "$previous"
  if [[ -e $dir ]]; then check_clean "$name"; fi
done

# Only previously managed, stamped profiles are eligible for orphan removal.
if [[ $2 == 1 && -f $manifest ]]; then
  while IFS= read -r name; do
    case "$name" in ''|.|..|node_modules|*[/\\]*|*[[:cntrl:]]*) continue ;; esac
    stamp=$root/$name/.dsh-nix-stamp
    [[ ! -e $expected/stamps/$name && -f $stamp && ! -L $stamp ]] || continue
    if grep -Eq '^/nix/store/[a-z0-9]+-dsh-profile-' "$stamp"; then check_clean "$name"; fi
  done < "$manifest"
fi
