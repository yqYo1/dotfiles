{ ... }:

{
  programs.dsh = {
    # services.dshWeb boots the web profile; headless stays for one-shot CLI.
    templates.web.enable = true;
    templates.web.userPatchesFile = ./providers.yml;
    templates.headless.enable = true;

    # The SDK and ACP surfaces are not used by this configuration.
    templates.sdk.enable = false;
    templates.sdk-minimal.enable = false;
    templates.acp.enable = false;

    removeOrphanProfiles = true;
  };
}
