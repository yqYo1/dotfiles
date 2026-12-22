{ config, pkgs, ... }:

let
  disable = id: {
    inherit id;
    disabled = true;
  };
in
{
  programs.dsh = {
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

    # services.dshWeb boots the web profile; headless stays for one-shot CLI.
    templates.web.enable = true;
    templates.headless.enable = true;

    # The SDK and ACP surfaces are not used by this configuration.
    templates.sdk.enable = false;
    templates.sdk-minimal.enable = false;
    templates.acp.enable = false;

    removeOrphanProfiles = true;
  };
}
