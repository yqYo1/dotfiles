{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.dsh;
  bundles = import ./profile-bundles.nix {
    inherit pkgs;
    dsh = cfg.package;
  };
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

    # The skill policy must reach every Web mode and both system prompts; the
    # subagent policy must reach Web presets with delegation tools and the
    # headless system prompt. The Web bundle also sets the shipped delegation
    # tools' subagent route.
    templates.web.extraPlugins = [ bundles.webBundle ];
    templates.headless.extraPlugins = [ bundles.headlessBundle ];
  };

  # Fail closed if the workspace patch is forced to null while DSH is enabled.
  assertions = lib.optional cfg.enable {
    assertion = cfg.homePatchesFile != null;
    message = "programs.dsh.homePatchesFile must not be null while DSH is enabled";
  };

  home.checks = lib.optional cfg.enable (import ./check-profiles.nix { inherit pkgs config; });
}
