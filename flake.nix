{
  description = "Home Manager configuration of yayoi";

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

      mkBroker =
        system:
        let
          pkgs = mkPkgs system;
        in
        pkgs.rustPlatform.buildRustPackage {
          pname = "dsh-token-broker";
          version = "0.1.0";
          src = lib.cleanSourceWith {
            src = ./broker;
            filter = path: _type: baseNameOf path != "target";
          };
          cargoLock.lockFile = ./broker/Cargo.lock;
          doCheck = true;
          meta = {
            description = "Mint DSH browser cookies behind Traefik without exposing the launch token";
            license = lib.licenses.mit;
            mainProgram = "dsh-token-broker";
          };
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
            # nix/apps/agent-skills.nix reads the agent-skills library and the skill
            # catalog sources (all flake inputs) from this.
            inputs = inputs;
            # The DSH broker is built by this flake; hand the derivation to the
            # Home Manager module so its systemd unit uses the same artifact.
            dshTokenBroker = mkBroker system;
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

          mkHmApp =
            name: command:
            let
              app = pkgs.writeShellApplication {
                name = "hm-${name}";
                runtimeInputs = [
                  home-manager.packages.${system}.home-manager
                ];
                text = ''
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
          packages.dsh-token-broker = mkBroker system;
          checks.dsh-token-broker = mkBroker system;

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
