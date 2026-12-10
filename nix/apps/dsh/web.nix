{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.dshWeb;
  helpers = import ./helpers.nix { inherit config lib pkgs; };

  start = pkgs.writeShellScript "dsh-web-start" ''
    set -eu
    host=$(${helpers.tailscaleAddress})
    if [ -z "$host" ]; then
      echo "dsh-web: ${cfg.tailscaleInterface} has no ${cfg.tailscaleFamily} address" >&2
      exit 1
    fi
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
    assertions = [
      {
        assertion = cfg.publicHost != "";
        message = "services.dshWeb.publicHost must be set to the browser-facing FQDN.";
      }
    ];

    systemd.user.services.dsh-web = {
      Unit = {
        Description = "DeepSeek Harness Web";
        After = [ "network-online.target" ];
        Wants = [ "network-online.target" ];
        StartLimitIntervalSec = 300;
        StartLimitBurst = 10;
      };

      Service = {
        Type = "simple";
        ExecStart = "${start}";
        WorkingDirectory = "%h";
        Environment = [
          "DSH_HOME=%h/.dsh"
          "PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin:/usr/local/bin:/usr/bin:/bin"
        ];
        Restart = "on-failure";
        RestartSec = 5;
        TimeoutStopSec = 30;
      }
      // lib.optionalAttrs cfg.waitForTailscale {
        ExecStartPre = "${helpers.waitForTailscale}";
      };

      Install.WantedBy = [ "default.target" ];
    };
  };
}
