#!/bin/env bash
set -euo pipefail

DOTDIR="$(git rev-parse --show-toplevel)"
cd -- "$DOTDIR"
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
mkdir -p -- "$XDG_CONFIG_HOME"
git submodule update --init --recursive

link_config() {
  local source=$1 target=$2
  if [[ -L $target && $target -ef $source ]]; then return 0; fi
  if [[ -e $target || -L $target ]]; then
    printf 'Refusing to overwrite %s\n' "$target" >&2
    exit 1
  fi
  ln -s -- "$source" "$target"
}

# Linux post-merge is a no-op, so never install it (avoid shared core.hooksPath).
# ~/.emacs.d: link only from a main checkout; linked worktrees are transient.
git_dir="$(git rev-parse --absolute-git-dir)"
common_dir="$(git rev-parse --path-format=absolute --git-common-dir)"
if [[ "$git_dir" -ef "$common_dir" ]]; then
  link_config "$DOTDIR/emacs" "$HOME/.emacs.d"
fi

if type nix > /dev/null 2>&1; then
  echo "Nix is already installed"
else
  echo "Nix not found"
  echo "Installing Nix..."
  curl -sSfL https://artifacts.nixos.org/nix-installer | sh -s -- install --extra-conf "extra-trusted-users = $(id -un)"
  source /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi

nix run .#switch

if type rustup > /dev/null 2>&1; then
  echo "Rust is already installed"
  rustup self update
  rustup update stable
else
  echo "Rust not found"
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
fi
