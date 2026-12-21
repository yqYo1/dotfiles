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
  broker = "${dshTokenBroker}/bin/dsh-token-broker";

  initEnv = pkgs.writeShellScript "dsh-token-broker-init-env" ''
    exec ${broker} --init-env-file ${lib.escapeShellArg cfg.brokerEnvironmentFile}
  '';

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
    exec ${broker}
  '';
in
{
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.hasPrefix "/" cfg.brokerEnvironmentFile;
        message = "services.dshWeb.brokerEnvironmentFile must be an absolute path.";
      }
    ];

    # systemd reads EnvironmentFile before even ExecCondition or ExecStartPre.
    # Only this short-lived unit needs write access to the home directory.
    systemd.user.services.dsh-token-broker-env = {
      Unit.Description = "Prepare the DSH broker environment file";
      Service = {
        Type = "oneshot";
        ExecStart = "${initEnv}";
        UMask = "0077";
        NoNewPrivileges = true;
      };
    };

    systemd.user.services.dsh-token-broker = {
      Unit = {
        Description = "DSH token cookie broker for Traefik";
        Requires = [ "dsh-token-broker-env.service" ];
        After = [
          "network-online.target"
          "dsh-token-broker-env.service"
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
        EnvironmentFile = lib.replaceStrings [ "%" ] [ "%%" ] cfg.brokerEnvironmentFile;
        Environment = helpers.brokerEnvironment ++ [
          "DSH_RUNTIME_DIR=%t/dsh-web"
          "DSH_BROKER_SECRET="
        ];
        ExecCondition = "${broker} --check-secret";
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
