{
  config,
  lib,
  pkgs,
  ...
}:

{
  programs.lazygit = {
    enable = true;
    settings = { };
    package = pkgs.writeShellScriptBin "lazygit" ''
      export LG_CONFIG_FILE="${config.xdg.configHome}/lazygit/config.yml''${LG_CONFIG_FILE:+,$LG_CONFIG_FILE}"
      exec ${lib.getExe pkgs.lazygit} "$@"
    '';
  };
}
