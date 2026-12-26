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

  stop = pkgs.writeShellScript "dsh-web-stop" ''
    set -eu
    ${helpers.tokenBrokerGuard} ${lib.escapeShellArg cfg.tokenFile}
    ${pkgs.coreutils}/bin/rm -f -- ${lib.escapeShellArg cfg.tokenFile}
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

    systemd.user.services.dsh-web = {
      Unit = {
        Description = "DeepSeek Harness Web";
        # Toggling telemetry changes the linked patch, not homePatchesFile or ExecStart.
        X-Restart-Triggers = lib.optional (patchSource != null) (toString patchSource);
        After = [ "network-online.target" ];
        Wants = [
          "network-online.target"
          "dsh-token-broker.service"
          "dsh-token-watch.service"
        ];
        StartLimitIntervalSec = 300;
        StartLimitBurst = 10;
      };

      Service = {
        Type = "simple";
        ExecStart = "${start}";
        ExecStopPost = "${stop}";
        RuntimeDirectory = "dsh-web";
        RuntimeDirectoryMode = "0700";
        WorkingDirectory = "%h";
        Environment = [
          "DSH_HOME=%h/.dsh"
          "DSH_RUNTIME_DIR=%t/dsh-web"
          "PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin:/usr/local/bin:/usr/bin:/bin"
        ];
        Restart = "on-failure";
        RestartSec = 5;
        TimeoutStopSec = 30;
      };

      Install.WantedBy = [ "default.target" ];
    };
  };
}
