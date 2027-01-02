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
    dsh-ghq = {
      url = "github:yqYo1/dsh-ghq";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    dsh-web-stop = {
      url = "github:yqYo1/dsh-web-stop";
      inputs.nixpkgs.follows = "nixpkgs";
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
      machines = import ./nix/base/machines.nix {
        inherit lib;
        machines = import ./nix/machines;
      };
      homeName = system: host: "${username}@${host}-${system}";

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
            # Remove once nixos-unstable includes nixpkgs f63203ccc11d and ceb426c0810a.
            (final: prev: {
              vue-language-server =
                if (lib.functionArgs prev.vue-language-server.override) ? pnpm_11_27_0 then
                  (prev.vue-language-server.override { pnpm_11_27_0 = prev.pnpm_11; }).overrideAttrs (old: {
                    # Newer pnpm needs the workspace packages in place during prune.
                    preInstall = lib.pipe old.preInstall [
                      (lib.splitString "\n")
                      (builtins.filter (line: !lib.hasInfix "packages.dontpruneme" line))
                      lib.concatLines
                    ];
                  })
                else
                  prev.vue-language-server;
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
          selectHome = import ./nix/base/select-home.nix {
            inherit lib;
            default = "${username}-${system}";
            targets = lib.mapAttrs (host: _: homeName system host) machines;
          };

          mkHmApp =
            name: text:
            let
              app = pkgs.writeShellApplication {
                name = "hm-${name}";
                runtimeInputs = [
                  home-manager.packages.${system}.home-manager
                ];
                inherit text;
              };
            in
            {
              type = "app";
              program = "${app}/bin/hm-${name}";
            };

          mkHostApp =
            name: command:
            mkHmApp name ''
              ${selectHome}
              exec home-manager ${command} --flake ".#$target" "$@"
            '';
        in
        {
          checks.machine-configs = import ./nix/checks/machine-configs.nix {
            inherit lib pkgs machines;
            configuration = host: self.homeConfigurations.${homeName system host};
          };
          checks.flake-lock-sync = import ./nix/checks/flake-lock-sync.nix {
            inherit lib pkgs;
          };

          # Exercise broker startup without materialising DSH profiles.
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
                  ./nix/features/dsh-web.nix
                  {
                    home.username = "ci";
                    home.homeDirectory = "/home/ci";
                    home.stateVersion = "26.11";
                    programs.dsh.templates =
                      lib.genAttrs
                        (builtins.attrNames
                          (import ./nix/apps/dsh/profiles.nix { inherit inputs pkgs; }).programs.dsh.templates
                        )
                        (_: {
                          enable = false;
                        });
                    services.dshWeb.dshPackage = pkgs.writeShellScriptBin "dsh" "exit 0";
                    services.dshWeb.publicHost = "ci.example.test";
                    # An absolute path inside the Linux builder's working directory.
                    services.dshWeb.brokerEnvironmentFile = "/proc/self/cwd/private %d path/broker.env";
                  }
                ];
                extraSpecialArgs = {
                  inherit
                    username
                    homeDirectory
                    dotfiles
                    inputs
                    ;
                  dshTokenBroker = inputs.dsh-token-broker.packages.${system}.default;
                };
              };
              # A telemetry-only change leaves the workspace patch and ExecStart unchanged.
              optedIn = enabled.extendModules {
                modules = [ { programs.dsh.telemetry.enable = true; } ];
              };
              homePatch = hm: toString hm.config.home.file.".dsh/cordis.patch.yml".source;
              web = hm: hm.config.systemd.user.services.dsh-web;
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
            assert !enabled.config.programs.dsh.telemetry.enable;
            assert homePatch optedIn == toString enabled.config.programs.dsh.homePatchesFile;
            assert homePatch enabled != homePatch optedIn;
            assert (web enabled).Service.ExecStart == (web optedIn).Service.ExecStart;
            assert lib.all (hm: (web hm).Unit.X-Restart-Triggers == [ (homePatch hm) ]) [
              enabled
              optedIn
            ];
            assert lib.all (hm: (web hm).Unit.X-SwitchMethod == "keep-old") [
              enabled
              optedIn
            ];
            assert lib.all (hm: (web hm).Service.Restart == "always") [
              enabled
              optedIn
            ];
            assert lib.all (
              hm:
              lib.all (unit: lib.elem unit (web hm).Unit.Wants) [
                "dsh-token-watch.service"
                "dsh-token-broker.service"
              ]
            ) [ enabled optedIn ];
            pkgs.linkFarm "dsh-web-enabled" (
              commands
              ++ [
                {
                  name = "broker-env";
                  path = import ./nix/checks/dsh-broker-env.nix { inherit lib pkgs enabled; };
                }
                {
                  name = "web-options";
                  path = import ./nix/apps/dsh/check-web-options.nix { inherit lib pkgs; };
                }
                {
                  name = "web-env";
                  path = import ./nix/checks/dsh-web-env.nix { inherit lib pkgs enabled; };
                }
              ]
            );

          apps = rec {
            switch = mkHostApp "switch" "switch -b backup";
            build = mkHostApp "build" "build";
            generations = mkHmApp "generations" ''
              for arg in "$@"; do
                case "$arg" in
                  --host|--host=*|--default)
                    printf 'generations takes no host selector: %s\n' "$arg" >&2
                    exit 2 ;;
                esac
              done
              exec home-manager generations "$@"
            '';
            default = switch;
          };
        };

      flake.homeConfigurations = lib.mergeAttrsList (
        map (
          system:
          {
            "${username}-${system}" = mkHomeConfiguration system [ ];
          }
          // lib.mapAttrs' (
            host: modules: lib.nameValuePair (homeName system host) (mkHomeConfiguration system modules)
          ) machines
        ) linuxSystems
      );
    };
}
