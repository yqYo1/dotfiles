{ inputs, pkgs, ... }:

{
  programs.dsh = {
    # services.dshWeb boots the web profile; headless stays for one-shot CLI.
    templates.web = {
      enable = true;
      userPatchesFile = ./web-patches.yml;
      extraPlugins = [
        inputs.dsh-ghq.packages.${pkgs.stdenv.hostPlatform.system}.default
        inputs.dsh-web-stop.packages.${pkgs.stdenv.hostPlatform.system}.default
        "@deepseek-ai/dsh-session-auto-resume"
        # Declare optional bundles here; enabling them in the Web plugin
        # manager edits package.json and blocks managed profile replacement.
        "@deepseek-ai/dsh-experimental-forge-bundle"
      ];
    };
    templates.headless.enable = true;

    # The SDK and ACP surfaces are not used by this configuration.
    templates.sdk.enable = false;
    templates.sdk-minimal.enable = false;
    templates.acp.enable = false;

    removeOrphanProfiles = true;
  };
}
