{ inputs, pkgs, ... }:

{
  programs.dsh = {
    # services.dshWeb boots the web profile; headless stays for one-shot CLI.
    templates.web = {
      enable = true;
      userPatchesFile = ./providers.yml;
      extraPlugins = [
        inputs.dsh-ghq.packages.${pkgs.stdenv.hostPlatform.system}.default
        "@deepseek-ai/dsh-session-auto-resume"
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
