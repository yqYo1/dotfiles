{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.dshWeb;
  helpers = import ./helpers.nix { inherit config lib pkgs; };

  patchSource = config.home.file.".dsh/cordis.patch.yml".source or null;

  # Content-addressed like the profile build, so a provider edit restarts Web.
  webTemplate = config.programs.dsh.templates.web or { };
  webPatchesFile = webTemplate.userPatchesFile or null;
  webPatchSource = if webPatchesFile == null then null else builtins.path { path = webPatchesFile; };
  webPlugins = if webTemplate.enable or false then webTemplate.extraPlugins or [ ] else [ ];

  startLimit = {
    StartLimitIntervalSec = 300;
    StartLimitBurst = 10;
  };

  stop = pkgs.writeShellScript "dsh-web-stop" ''
    set -eu
    ${helpers.tokenBrokerGuard} ${lib.escapeShellArg cfg.tokenFile}
    ${pkgs.coreutils}/bin/rm -f -- ${lib.escapeShellArg cfg.tokenFile}
  '';

  # Create the Web keys file on launch; never source or rewrite an existing file.
  initKeys = pkgs.writeShellScript "dsh-web-init-keys" ''
    set -eu
    ${helpers.tokenBrokerGuard} ${lib.escapeShellArg cfg.tokenFile}
    file=${lib.escapeShellArg helpers.keysEnvironmentFile}
    if [[ ! -e "$file" && ! -L "$file" ]]; then
      umask 077
      ${pkgs.coreutils}/bin/mkdir -p -- "''${file%/*}"
      # Never truncate a file created concurrently. Check the result below.
      (set -C; : > "$file") 2>/dev/null || true
    fi
    if [[ ! -f "$file" || ! -r "$file" ]]; then
      echo 'dsh-web: expected a readable regular file at the Web keys path' >&2
      exit 1
    fi
  '';

  start = pkgs.writeShellScript "dsh-web-start" ''
    set -eu
    runtime="''${DSH_RUNTIME_DIR:?}"
    host="127.$((RANDOM % 254 + 1)).$((RANDOM % 254 + 1)).$((RANDOM % 254 + 1))"
    mkdir -p "$runtime"
    printf '%s\n' "$host" > "$runtime/loopback"
    chmod 600 "$runtime/loopback"
    exec ${cfg.dshPackage}/bin/dsh web --no-open \
      --host "$host" \
      --port ${toString cfg.port} \
      --public-url ${lib.escapeShellArg helpers.publicUrl}${
        lib.concatMapStrings (
          trustedHost: " --trusted-host ${lib.escapeShellArg trustedHost}"
        ) helpers.trustedHosts
      }${lib.concatMapStrings (arg: " ${lib.escapeShellArg arg}") cfg.extraArgs}
  '';
in
{
  config = lib.mkIf cfg.enable {
    home.activation.checkDshTokenPaths = lib.hm.dag.entryBefore [
      "checkLinkTargets"
      "writeBoundary"
    ] "${helpers.tokenBrokerGuard} ${lib.escapeShellArg cfg.tokenFile}";

    # systemd needs the directory when applying the units' path restrictions.
    home.activation.ensureDshTokenDir =
      lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "writeBoundary" ]
        ''
          (umask 077; run mkdir -p -- ${lib.escapeShellArg (builtins.dirOf cfg.tokenFile)})
        '';

    # Add an ordering edge to Home Manager's reload hook without replacing its script.
    home.activation.reloadSystemd = lib.hm.dag.entryAfter [ "dshProfiles" ] (lib.mkDefault "");

    # Also provision the editable file when the user manager is not running.
    home.activation.ensureDshWebKeysFile =
      lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "writeBoundary" ]
        ''
          run ${initKeys}
        '';

    # systemd reads EnvironmentFile before even ExecCondition or ExecStartPre.
    systemd.user.services.dsh-web-env = {
      Unit = startLimit // {
        Description = "Prepare the DSH Web environment file";
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${initKeys}";
        UMask = "0077";
        NoNewPrivileges = true;
      };
    };

    systemd.user.services.dsh-web = {
      Unit = startLimit // {
        Description = "DeepSeek Harness Web";
        # Startup patches and the bundle list can change without changing ExecStart.
        X-Restart-Triggers =
          lib.optional (patchSource != null) (toString patchSource)
          ++ lib.optional (webPatchSource != null) (toString webPatchSource)
          ++ lib.optional (webPlugins != [ ]) (builtins.hashString "sha256" (builtins.toJSON webPlugins));
        # Reload unit definitions on switch without stopping the running process.
        # Restart=always then starts the newly loaded definition after a clean exit.
        X-SwitchMethod = "keep-old";
        After = [
          "network-online.target"
          "dsh-web-env.service"
        ];
        Wants = [
          "network-online.target"
          "dsh-token-broker.service"
          "dsh-token-watch.service"
        ];
        Requires = [ "dsh-web-env.service" ];
      };

      Service = {
        Type = "simple";
        # The required oneshot checks the file at startup. Do not block token
        # cleanup in ExecStopPost if the file is removed while Web is running.
        EnvironmentFile = "-" + lib.replaceStrings [ "%" ] [ "%%" ] helpers.keysEnvironmentFile;
        ExecStart = "${start}";
        ExecStopPost = "${stop}";
        RuntimeDirectory = "dsh-web";
        RuntimeDirectoryMode = "0700";
        WorkingDirectory = "%h";
        Environment = [
          "DSH_HOME=%h/.dsh"
          "DSH_RUNTIME_DIR=%t/dsh-web"
          # Keep the profile links so new commands follow Home Manager and Nix upgrades.
          "PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/usr/local/bin:/usr/bin:/bin"
        ];
        # DSH exits 0 on SIGTERM and ctx.appExit(0); keep the service restarting
        # on any exit. An explicit systemctl stop still stops it.
        Restart = "always";
        RestartSec = 5;
        TimeoutStopSec = 90;
      };

      Install.WantedBy = [ "default.target" ];
    };
  };
}
