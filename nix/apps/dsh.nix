{ inputs, pkgs, ... }:

{
  # Every shipped profile template is installed: web (browser UI), headless
  # (one-shot CLI), sdk, sdk-minimal and acp. Their bundles are read from the
  # installed dsh, so nothing is packaged or configured here. Naming any
  # template would replace the option default, so the list is left untouched
  # and a future upstream template is picked up the same way.
  programs.dsh = {
    enable = true;
    # dsh-nix's own build, so the artifact matches the cache that dsh-nix
    # publishes. Building it here instead would produce an uncached variant.
    package = inputs.dsh-nix.packages.${pkgs.stdenv.hostPlatform.system}.dsh;
  };
}
