{
  config,
  lib,
  pkgs,
  dotfiles,
  ...
}:

let
  mkConfigEntries = import ../base/config-entries.nix { inherit lib; };

  catppuccinZshFsh = pkgs.fetchFromGitHub {
    owner = "catppuccin";
    repo = "zsh-fsh";
    rev = "a9bdf479f8982c4b83b5c5005c8231c6b3352e2a";
    hash = "sha256-WeqvsKXTO3Iham+2dI1QsNZWA8Yv9BHn1BgdlvR8zaw=";
  };
  # Run the retab test from the store copy with -u NONE so no plugins load.
  retabCheck = pkgs.runCommand "nvim-retab-test" { } ''
    export HOME="$TMPDIR/home"
    export XDG_CACHE_HOME="$HOME/.cache"
    export XDG_STATE_HOME="$HOME/.local/state"
    export XDG_DATA_HOME="$HOME/.local/share"
    mkdir -p "$HOME"
    ${lib.getExe pkgs.neovim} --headless -u NONE -i NONE -n -l ${dotfiles}/nvim/tests/retab.lua
    printf 'passed\n' > "$out"
  '';
in
{
  home.checks = [ retabCheck ];

  xdg = {
    enable = true;

    configFile = {
      "zeno/config.yml".text = ''
        snippets:
          - name: git status
            keyword: gs
            snippet: git status --short --branch
      '';

      "fsh/catppuccin-${config.catppuccin.flavor}.ini".source =
        "${catppuccinZshFsh}/themes/catppuccin-${config.catppuccin.flavor}.ini";
    }
    // mkConfigEntries dotfiles [
      "aicommit2"
      "claude"
      "git"
      "lazygit"
      "nvim"
      "wezterm"
    ];
  };
}
