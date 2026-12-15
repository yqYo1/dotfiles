{
  config,
  lib,
  pkgs,
  dshTokenBroker,
  ...
}:

let
  cfg = config.services.dshWeb;
  helpers = import ./helpers.nix { inherit config lib pkgs; };

  start = pkgs.writeShellScript "dsh-token-broker-start" ''
    set -eu
    runtime="''${DSH_RUNTIME_DIR:?}"
    tries=0
    while [ ! -s "$runtime/loopback" ]; do
      tries=$((tries + 1))
      if [ "$tries" -ge 60 ]; then
        echo "dsh-token-broker: dsh-web did not publish a loopback address" >&2
        exit 1
      fi
      ${pkgs.coreutils}/bin/sleep 1
    done
    broker_host=$(${helpers.tailscaleAddress})
    if [ -z "$broker_host" ]; then
      echo "dsh-token-broker: ${cfg.tailscaleInterface} has no ${cfg.tailscaleFamily} address" >&2
      exit 1
    fi
    export DSH_BROKER_HOST="$broker_host"
    export DSH_BROKER_PORT="${toString cfg.port}"
    export DSH_UPSTREAM="http://$(${pkgs.coreutils}/bin/cat "$runtime/loopback"):${toString cfg.port}"
    exec ${dshTokenBroker}/bin/dsh-token-broker
  '';
in
{
  config = lib.mkIf cfg.enable {
    systemd.user.services.dsh-token-broker = {
      Unit = {
        Description = "DSH token cookie broker for Traefik";
        After = [
          "network-online.target"
          "dsh-web.service"
          "dsh-token-watch.service"
        ];
        Wants = [
          "network-online.target"
          "dsh-token-watch.service"
        ];
        PartOf = [ "dsh-web.service" ];
        BindsTo = [ "dsh-web.service" ];
        StartLimitIntervalSec = 300;
        StartLimitBurst = 10;
      };

      Service = {
        Type = "simple";
        EnvironmentFile = cfg.brokerEnvironmentFile;
        Environment = helpers.brokerEnvironment ++ [ "DSH_RUNTIME_DIR=%t/dsh-web" ];
        ExecStart = "${start}";
        Restart = "on-failure";
        RestartSec = 3;
        TimeoutStartSec = 150;
        MemoryMax = "64M";
        TasksMax = 64;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = "read-only";
        ReadOnlyPaths = [ (builtins.dirOf cfg.tokenFile) ];
        ProtectKernelTunables = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_NETLINK"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        UMask = "0077";
      }
      // lib.optionalAttrs cfg.waitForTailscale {
        ExecStartPre = "${helpers.waitForTailscale}";
      };

      Install.WantedBy = [ "default.target" ];
    };
  };
}
