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
    # Self-authored commands live under cmd/ with their own flake. This
    # repository only consumes the package; the build, dependencies, and tests
    # stay in the subflake.
    dsh-token-broker = {
      # A path input keeps local edits live. The subflake points Cargo's
      # target dir at the repository's /target/ so the input never carries
      # build output.
      url = "path:./cmd/dsh-token-broker";
      # Shared inputs must resolve to the same store path in both flakes.
      # Every subflake gets this line; the flake-lock-sync check enforces it.
      inputs.nixpkgs.follows = "nixpkgs";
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

      # Every flake under cmd/ is an independent application. It must be
      # declared here with `inputs.nixpkgs.follows = "nixpkgs"` (so the build
      # uses this flake's nixpkgs) and its own lock must pin the same nixpkgs,
      # so standalone builds match the Home Manager build.
      cmdEntries = builtins.readDir ./cmd;
      cmdSubflakes = builtins.filter (
        name:
        cmdEntries.${name} == "directory" && builtins.pathExists (./cmd + "/${name}/flake.nix")
      ) (builtins.attrNames cmdEntries);
      flakeLock = builtins.fromJSON (builtins.readFile ./flake.lock);
      rootNixpkgs = flakeLock.nodes.${flakeLock.nodes.root.inputs.nixpkgs}.locked;
      subflakeProblems = lib.concatMap (
        name:
        let
          declared = inputs.${name} or null;
          lockPath = ./cmd + "/${name}/flake.lock";
          subLock =
            if builtins.pathExists lockPath then builtins.fromJSON (builtins.readFile lockPath) else null;
          followsOk =
            declared != null
            && declared.inputs ? nixpkgs
            && declared.inputs.nixpkgs.outPath == inputs.nixpkgs.outPath;
          lockOk =
            subLock != null
            && subLock.nodes ? nixpkgs
            && (subLock.nodes.nixpkgs.locked.narHash or null) == rootNixpkgs.narHash;
        in
        lib.optional (!followsOk)
          "cmd/${name}: declare it in flake.nix as an input with `inputs.nixpkgs.follows = \"nixpkgs\"`"
        ++ lib.optional (!lockOk)
          "cmd/${name}/flake.lock: nixpkgs does not match the root; run `nix flake update` in cmd/${name}"
      ) cmdSubflakes;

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
            # nix/agent-skills/default.nix reads the agent-skills library and the skill
            # catalog sources (all flake inputs) from this.
            inputs = inputs;
            # The broker is an independent flake under cmd/; this flake only
            # passes its package to the Home Manager module.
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
          checks.flake-lock-sync =
            if subflakeProblems != [ ] then
              throw (
                "subflake inputs are out of sync with the root flake:\n"
                + lib.concatStringsSep "\n" subflakeProblems
              )
            else
              pkgs.runCommand "flake-lock-sync" { } "touch $out";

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
