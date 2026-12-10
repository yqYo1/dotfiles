# Binary caches this configuration uses. `nix/home.nix` turns them into the
# user's nix.conf, so they only need to be listed here.
#
# The `yqyo1` cache proxies the `nix-community` and `devenv` caches, so Cachix
# advertises their public keys next to its own.
{
  substituters = [
    "https://catppuccin.cachix.org"
    "https://cache.numtide.com"
    "https://yqyo1.cachix.org"
  ];

  trustedPublicKeys = [
    "catppuccin.cachix.org-1:noG/4HkbhJb+lUAdKrph6LaozJvAeEEZj4N732IysmU="
    "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    "yqyo1.cachix.org-1:8v2GAv9lm0AURGOHo92N4+lgAhVE0+v8ou3DFT7hDEg="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
  ];
}
