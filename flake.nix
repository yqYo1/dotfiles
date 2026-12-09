{
  description = "Home Manager configuration of yayoi";

  nixConfig = {
    extra-substituters = [
      "https://catppuccin.cachix.org"
      "https://cache.numtide.com"
      "https://yqyo1.cachix.org"
    ];
    # The `yqyo1` cache proxies the nix-community and devenv caches, so Cachix
    # advertises their keys too; without them those paths are rebuilt.
    extra-trusted-public-keys = [
      "catppuccin.cachix.org-1:noG/4HkbhJb+lUAdKrph6LaozJvAeEEZj4N732IysmU="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "yqyo1.cachix.org-1:8v2GAv9lm0AURGOHo92N4+lgAhVE0+v8ou3DFT7hDEg="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
    ];
  };

  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
    aicommit2.url = "github:tak-bro/aicommit2";
    catppuccin.url = "github:catppuccin/nix";
    flake-parts.url = "github:hercules-ci/flake-parts";
    systems.url = "github:nix-systems/x86_64-linux";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
    };
    dsh-nix = {
      url = "github:yqYo1/dsh-nix";
    };
    agent-skills = {
      url = "github:Kyure-A/agent-skills-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    mattpocock-skills = {
      url = "github:mattpocock/skills";
      flake = false;
    };
    intel-skills = {
      url = "github:intel/skills";
      flake = false;
    };
    intel-gpu-ai-skills = {
      url = "github:intel/gpu-ai-skills";
      flake = false;
    };
    uxl-skills = {
      url = "github:uxlfoundation/skills";
      flake = false;
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      home-manager,
      aicommit2,
      catppuccin,
      dsh-nix,
      flake-parts,
      llm-agents,
      systems,
      ...
    }:
    let
      lib = nixpkgs.lib;
      username = "yayoi";
      homeDirectory = "/home/${username}";
      dotfiles = self.outPath;
      linuxSystems = import systems;

      mkPkgs =
        system:
        import nixpkgs {
          inherit system;
          config.allowUnfree = true;
          overlays = [
            # Use llm-agents' own package set. The shared-nixpkgs overlay
            # rebuilds its packages against this flake's nixpkgs, which makes
            # compiled packages (omp) a different derivation from the build
            # llm-agents publishes, so no binary cache can serve them.
            (final: prev: { llm-agents = llm-agents.packages.${system}; })
            (final: prev: {
              # codex sandbox
              # llm-agents = prev.llm-agents // {
              #   codex = prev.llm-agents.codex.overrideAttrs (old: {
              #     postFixup = builtins.replaceStrings [ "--prefix PATH :" ] [ "--suffix PATH :" ] old.postFixup;
              #   });
              # };
              aicommit2 = aicommit2.packages.${system}.default;
              llm-agents = prev.llm-agents // {
                dsh = prev.llm-agents.dsh.overrideAttrs (old: {
                  postInstall = (old.postInstall or "") + ''
                              addon="$out/lib/node_modules/@deepseek-ai/dsh/node_modules/node-addon-require-builtin/lib/index.js"

                              if [ ! -f "$addon" ]; then
                                echo "error: node-addon-require-builtin not found: $addon" >&2
                                exit 1
                              fi

                              cat > "$addon" <<'EOF'
                    'use strict';

                    function isAllowedInternalId(_id) {
                      return true;
                    }

                    function requireBuiltin(id) {
                      return require(id);
                    }

                    module.exports = {
                      isAllowedInternalId,
                      requireBuiltin,
                    };
                    EOF
                  '';
                });
              };
            })
          ];
        };

      mkHomeConfiguration =
        system:
        home-manager.lib.homeManagerConfiguration {
          pkgs = mkPkgs system;

          modules = [
            "${dotfiles}/nix/home.nix"
            catppuccin.homeModules.catppuccin
            dsh-nix.homeManagerModules.dsh
            inputs.agent-skills.homeManagerModules.default
          ];

          extraSpecialArgs = {
            inherit username homeDirectory dotfiles;
            # nix/agent-skills.nix reads the agent-skills library and the skill
            # catalog sources (all flake inputs) from this.
            inputs = inputs;
          };
        };
    in
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = linuxSystems;

      perSystem =
        { system, ... }:
        let
          pkgs = mkPkgs system;
          hmAttr = "${username}-${system}";

          # `nixConfig` only applies to this evaluation, never to the `nix build`
          # home-manager spawns, so hand the caches over through the environment.
          # Reading them back keeps them in sync (the parser needs a literal set).
          cacheConfig =
            let
              caches = (import ./flake.nix).nixConfig;
            in
            lib.concatStringsSep "\n" [
              "extra-substituters = ${lib.concatStringsSep " " caches.extra-substituters}"
              "extra-trusted-public-keys = ${lib.concatStringsSep " " caches.extra-trusted-public-keys}"
            ];

          mkHmApp =
            name: command:
            let
              app = pkgs.writeShellApplication {
                name = "hm-${name}";
                runtimeInputs = [
                  home-manager.packages.${system}.home-manager
                ];
                text = ''
                  if [ -n "''${NIX_CONFIG-}" ]; then
                    export NIX_CONFIG="$NIX_CONFIG
                  ${cacheConfig}"
                  else
                    export NIX_CONFIG="${cacheConfig}"
                  fi
                  exec home-manager ${command} "$@"
                '';
              };
            in
            {
              type = "app";
              program = "${app}/bin/hm-${name}";
            };
        in
        {
          apps = rec {
            switch = mkHmApp "switch" "switch -b backup --flake .#${hmAttr}";
            build = mkHmApp "build" "build --flake .#${hmAttr}";
            generations = mkHmApp "generations" "generations --flake .#${hmAttr}";
            default = switch;
          };
        };

      flake.homeConfigurations = lib.genAttrs (map (system: "${username}-${system}") linuxSystems) (
        name:
        let
          system = lib.removePrefix "${username}-" name;
        in
        mkHomeConfiguration system
      );
    };
}
