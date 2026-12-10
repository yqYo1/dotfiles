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
in
{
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
