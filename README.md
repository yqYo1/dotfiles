# dotfiles

## init
WIP
### linux
1. install nix

   ```bash
   curl -sSfL https://artifacts.nixos.org/nix-installer | sh -s -- install \
     --extra-conf "extra-trusted-users = $(id -un)" \
     --extra-conf "extra-substituters = https://catppuccin.cachix.org https://cache.numtide.com https://yqyo1.cachix.org" \
     --extra-conf "extra-trusted-public-keys = catppuccin.cachix.org-1:noG/4HkbhJb+lUAdKrph6LaozJvAeEEZj4N732IysmU= niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g= yqyo1.cachix.org-1:8v2GAv9lm0AURGOHo92N4+lgAhVE0+v8ou3DFT7hDEg= nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs= devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
   ```

   Nix ignores a flake's `nixConfig` unless `--accept-flake-config` is passed,
   so the binary caches are configured system-wide here.

2. run cmd on repo root

   ```bash
   nix run .#switch
   ```
