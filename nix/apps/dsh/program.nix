{ inputs, pkgs, ... }:

{
  programs.dsh = {
    enable = true;
    # Use dsh-nix's build so the artifact matches its cache.
    package = inputs.dsh-nix.packages.${pkgs.stdenv.hostPlatform.system}.dsh;
  };
}
