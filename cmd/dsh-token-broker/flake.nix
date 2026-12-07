{
  description = "DSH token broker: mint DSH browser cookies behind Traefik";

  # Independent application flake. The parent dotfiles flake consumes
  # `packages.<system>.default`; the build, dependencies, and tests live here.
  inputs.nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs: {
        default = pkgs.rustPlatform.buildRustPackage {
          pname = "dsh-token-broker";
          version = "0.1.0";
          src = pkgs.lib.cleanSourceWith {
            src = ./.;
            # `target` and `.cargo` are local development aids: Cargo's target
            # dir points outside this flake, and its config must not leak into
            # the sandboxed build.
            filter =
              path: _type:
              let
                base = baseNameOf path;
              in
              base != "target" && base != ".cargo";
          };
          cargoLock.lockFile = ./Cargo.lock;
          doCheck = true;
          meta = {
            description = "Mint DSH browser cookies behind Traefik without exposing the launch token";
            license = pkgs.lib.licenses.mit;
            mainProgram = "dsh-token-broker";
          };
        };
      });

      checks = forAllSystems (pkgs: {
        default = self.packages.${pkgs.system}.default;
      });
    };
}
