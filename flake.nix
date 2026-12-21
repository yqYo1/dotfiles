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
    dsh-token-broker = {
      url = "path:./cmd/dsh-token-broker";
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
            # Use llm-agents' own package set so compiled packages match its cache.
            (final: prev: { llm-agents = llm-agents.packages.${system}; })
            (final: prev: {
              aicommit2 = aicommit2.packages.${system}.default;
            })
          ];
        };

      mkHomeConfiguration =
        system: extraModules:
        home-manager.lib.homeManagerConfiguration {
          pkgs = mkPkgs system;

          modules = [
            "${dotfiles}/nix/home.nix"
            catppuccin.homeModules.catppuccin
            dsh-nix.homeManagerModules.dsh
            inputs.agent-skills.homeManagerModules.default
          ]
          ++ extraModules;

          extraSpecialArgs = {
            inherit username homeDirectory dotfiles;
            inputs = inputs;
            dshTokenBroker = inputs.dsh-token-broker.packages.${system}.default;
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
          checks.flake-lock-sync = import ./nix/checks/flake-lock-sync.nix {
            inherit lib pkgs;
          };

          # Exercise the enabled DSH Web path with a minimal Home Manager
          # configuration: the default home.nix keeps it disabled, so this is
          # the only place the units are evaluated. Disable the templates to
          # avoid materialising DSH profiles during the check.
          checks.dsh-web-enabled =
            let
              enabled = home-manager.lib.homeManagerConfiguration {
                pkgs = mkPkgs system;
                modules = [
                  "${home-manager}/modules/systemd.nix"
                  dsh-nix.homeManagerModules.dsh
                  ./nix/apps/dsh/options.nix
                  ./nix/apps/dsh/program.nix
                  ./nix/apps/dsh/web.nix
                  ./nix/apps/dsh/token-watch.nix
                  ./nix/apps/dsh/token-broker.nix
                  ./nix/apps/dsh/service.nix
                  {
                    home.username = "ci";
                    home.homeDirectory = "/home/ci";
                    home.stateVersion = "26.11";
                    programs.dsh.templates =
                      lib.genAttrs (builtins.attrNames (import ./nix/apps/dsh/profiles.nix { }).programs.dsh.templates)
                        (_: {
                          enable = false;
                        });
                    services.dshWeb.enable = true;
                    services.dshWeb.dshPackage = pkgs.writeShellScriptBin "dsh" "exit 0";
                  }
                ];
                extraSpecialArgs = {
                  inherit
                    username
                    homeDirectory
                    dotfiles
                    inputs
                    ;
                  dshTokenBroker = pkgs.writeShellScriptBin "dsh-token-broker" "exit 0";
                };
              };
              broker = enabled.config.systemd.user.services.dsh-token-broker;
              unitCommands =
                name:
                let
                  service = enabled.config.systemd.user.services.${name}.Service;
                  flatten =
                    value:
                    if value == null then
                      [ ]
                    else if builtins.isList value then
                      lib.concatMap flatten value
                    else
                      [ value ];
                in
                flatten [
                  (service.ExecStart or null)
                  (service.ExecStartPre or null)
                  (service.ExecStopPost or null)
                ];
              commands =
                lib.concatMap
                  (
                    name:
                    lib.imap0 (index: command: {
                      name = "${name}-${toString index}";
                      path = command;
                    }) (unitCommands name)
                  )
                  [
                    "dsh-web"
                    "dsh-token-watch"
                    "dsh-token-broker-env"
                    "dsh-token-broker"
                  ];
            in
            assert builtins.elem "dsh-token-broker-env.service" broker.Unit.Requires;
            assert builtins.elem "dsh-token-broker-env.service" broker.Unit.After;
            assert lib.hasSuffix " --check-secret" broker.Service.ExecCondition;
            pkgs.linkFarm "dsh-web-enabled" commands;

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
        mkHomeConfiguration system [ ]
      );
    };
}
