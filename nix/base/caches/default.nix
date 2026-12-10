{ pkgs, ... }:

let
  caches = import ./caches.nix;
in
{
  # Nix ignores a flake's `nixConfig`, so the caches are trusted through the
  # user's nix.conf. This assumes the user is in `trusted-users`; the installer
  # in README adds that.
  nix = {
    package = pkgs.nix;
    settings = {
      extra-substituters = caches.substituters;
      extra-trusted-public-keys = caches.trustedPublicKeys;
    };
  };
}
