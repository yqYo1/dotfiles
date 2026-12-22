{
  config,
  lib,
  pkgs,
  ...
}:

let
  disable = id: {
    inherit id;
    disabled = true;
  };
in
{
  programs.dsh = {
    enable = true;

    # Use the home layer: changing a template would replace the profile and its UI edits.
    homePatchesFile = pkgs.writeText "dsh-defaults.yml" (
      builtins.toJSON [
        # DSH_TELEMETRY_DISABLED alone leaves both model request extensions active.
        (disable "session-telemetry-otel")
        (disable "session-log-deepseek")
        (disable "plugin-package-inventory-deepseek")
        (disable "desktop-product-telemetry")
        (disable "product-analytics")
        {
          id = "workspace-controller";
          # DSH creates deepseek-harness/default-workspace below this parent on first use.
          config.documentsDirectory = config.xdg.dataHome;
        }
      ]
    );
  };

  home.checks = lib.optional config.programs.dsh.enable (
    import ./check-profiles.nix { inherit pkgs config; }
  );
}
