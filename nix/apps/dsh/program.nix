{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.dsh;
in
{
  programs.dsh = {
    enable = true;

    # dsh-nix adds the telemetry opt-out after this machine-specific patch.
    homePatchesFile = pkgs.writeText "dsh-defaults.yml" (
      builtins.toJSON [
        {
          id = "workspace-controller";
          # DSH creates deepseek-harness/default-workspace below this parent on first use.
          config.documentsDirectory = config.xdg.dataHome;
        }
      ]
    );
  };

  # Fail closed if the workspace patch is forced to null while DSH is enabled.
  assertions = lib.optional cfg.enable {
    assertion = cfg.homePatchesFile != null;
    message = "programs.dsh.homePatchesFile must not be null while DSH is enabled";
  };

  home.checks = lib.optional cfg.enable (import ./check-profiles.nix { inherit pkgs config; });
}
