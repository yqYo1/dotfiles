{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Keep generated text out of LazyGit's shell templates.
  aicommit = pkgs.writeShellApplication {
    name = "lazygit-aicommit";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.aicommit2
      pkgs.fzf
      pkgs.git
      pkgs.jq
    ];
    text = builtins.readFile ./aicommit.sh;
  };
in
{
  programs.lazygit = {
    enable = true;

    package = pkgs.writeShellScriptBin "lazygit" ''
      _lg_config=${lib.escapeShellArg "${config.xdg.configHome}/lazygit/config.yml"}
      case ",''${LG_CONFIG_FILE-}," in
        *",$_lg_config,"*) ;;
        *) LG_CONFIG_FILE="''${_lg_config}''${LG_CONFIG_FILE:+,$LG_CONFIG_FILE}"; export LG_CONFIG_FILE ;;
      esac
      exec ${lib.getExe pkgs.lazygit} "$@"
    '';

    settings = {
      os.editPreset = "nvim";

      customCommands = [
        {
          key = "c";
          context = "files";
          description = "Generate commit message with aicommit2";
          output = "terminal";
          command = "${lib.getExe aicommit} quick";
        }
        {
          key = "C";
          context = "files";
          description = "Generate commit message (long) with aicommit2";
          output = "terminal";
          command = "${lib.getExe aicommit} edit";
        }
      ];
    };
  };
}
