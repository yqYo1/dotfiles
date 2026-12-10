{
  config,
  inputs,
  lib,
  pkgs,
  dshTokenBroker,
  ...
}:
let
  cfg = config.services.dshWeb;

  tokenWatch = pkgs.writeShellApplication {
    name = "dsh-token-watch";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnused
      pkgs.systemd
    ];
    text = builtins.readFile ./token-watch.sh;
  };

  waitForTailscale = pkgs.writeShellScript "dsh-wait-tailscale" ''
    set -eu
    tries=0
    while [ "$tries" -lt 60 ]; do
      if ${pkgs.iproute2}/bin/ip -${
        if cfg.tailscaleFamily == "ipv6" then "6" else "4"
      } -o addr show dev ${lib.escapeShellArg cfg.tailscaleInterface} 2>/dev/null \
        | ${pkgs.gnugrep}/bin/grep -q "${
          if cfg.tailscaleFamily == "ipv6" then "inet6" else "inet"
        } ${cfg.tailscaleAddressPrefix}"; then
        exit 0
      fi
      tries=$((tries + 1))
      sleep 1
    done
    echo "dsh-web: ${cfg.tailscaleInterface} did not receive an address with prefix ${cfg.tailscaleAddressPrefix}" >&2
    exit 1
  '';

  publicScheme = if cfg.publicHttps then "https" else "http";
  publicUrl = "${publicScheme}://${cfg.publicHost}/";

  trustedHosts = [ cfg.publicHost ] ++ cfg.extraTrustedHosts;
  dshArgs = [
    "${cfg.dshPackage}/bin/dsh"
    "web"
    "--no-open"
    "--host"
    cfg.host
    "--port"
    (toString cfg.port)
    "--public-url"
    publicUrl
  ]
  ++ lib.concatMap (host: [
    "--trusted-host"
    host
  ]) trustedHosts
  ++ cfg.extraArgs;

  brokerEnvironment = [
    "DSH_PUBLIC_HOST=${cfg.publicHost}"
    "DSH_UPSTREAM=http://127.0.0.1:${toString cfg.port}"
    "DSH_TOKEN_FILE=${cfg.tokenFile}"
    "DSH_BROKER_HOST=${cfg.brokerHost}"
    "DSH_BROKER_PORT=${toString cfg.brokerPort}"
    "DSH_PUBLIC_HTTPS=${if cfg.publicHttps then "1" else "0"}"
  ];
in
{
  options.services.dshWeb = {
    enable = lib.mkEnableOption "DSH Web as a tailnet-bound systemd user service behind Traefik";

    host = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Concrete local tailnet IP for `dsh web --host`.";
    };

    brokerHost = lib.mkOption {
      type = lib.types.str;
      default = cfg.host;
      defaultText = lib.literalExpression "config.services.dshWeb.host";
      description = "Concrete local tailnet IP the broker binds.";
    };

    publicHost = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Browser-facing authority used by Traefik (for example dsh.example.com).";
    };

    publicHttps = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether the browser-facing URL is HTTPS.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3080;
      description = "DSH Web listen port.";
    };

    brokerPort = lib.mkOption {
      type = lib.types.port;
      default = 3081;
      description = "Token broker listen port.";
    };

    dshPackage = lib.mkOption {
      type = lib.types.package;
      default = config.programs.dsh.package;
      defaultText = lib.literalExpression "config.programs.dsh.package";
      description = "DSH package providing the `dsh` executable.";
    };

    tokenFile = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/.dsh/web-token";
      description = "0600 file written by the token watcher and read by the broker.";
    };

    brokerEnvironmentFile = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.configHome}/dsh/broker.env";
      description = "EnvironmentFile containing DSH_BROKER_SECRET (mode 0600).";
    };

    tailscaleInterface = lib.mkOption {
      type = lib.types.str;
      default = "tailscale0";
      description = "Tailnet interface name used by the startup wait.";
    };

    tailscaleFamily = lib.mkOption {
      type = lib.types.enum [
        "ipv4"
        "ipv6"
      ];
      default = "ipv4";
      description = "Address family used by the startup wait.";
    };

    tailscaleAddressPrefix = lib.mkOption {
      type = lib.types.str;
      default = "100.";
      description = "Address prefix the startup wait expects on the tailnet interface.";
    };

    waitForTailscale = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Wait for the tailnet address before starting DSH and the broker.";
    };

    extraTrustedHosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional `--trusted-host` authorities.";
    };

    extraArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional arguments appended to the `dsh web` command.";
    };
  };

  config = lib.mkMerge [
    {
      # Install dsh itself; the shipped profile templates are read from the
      # installed package, so nothing is listed here.
      programs.dsh = {
        enable = true;
        # dsh-nix's own build, so the artifact matches its cache.
        package = inputs.dsh-nix.packages.${pkgs.stdenv.hostPlatform.system}.dsh;
      };
    }

    (lib.mkIf cfg.enable {
      assertions = [
        {
          assertion = cfg.host != "";
          message = "services.dshWeb.host must be set to a concrete local tailnet IP.";
        }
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
          # Bound crash loops without preventing normal restarts.
          StartLimitIntervalSec = 300;
          StartLimitBurst = 10;
        };

        Service = {
          Type = "simple";
          ExecStart = lib.escapeShellArgs dshArgs;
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
          ExecStartPre = "${waitForTailscale}";
        };

        Install.WantedBy = [ "default.target" ];
      };

      systemd.user.services.dsh-token-watch = {
        Unit = {
          Description = "Capture the DSH Web launch token";
          After = [ "dsh-web.service" ];
          PartOf = [ "dsh-web.service" ];
          StartLimitIntervalSec = 300;
          StartLimitBurst = 10;
        };

        Service = {
          Type = "simple";
          ExecStart = "${tokenWatch}/bin/dsh-token-watch";
          Environment = [
            "DSH_UNIT=dsh-web.service"
            "DSH_TOKEN_FILE=${cfg.tokenFile}"
          ];
          Restart = "always";
          RestartSec = 2;
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = "read-only";
          ReadWritePaths = [ "${config.home.homeDirectory}/.dsh" ];
          ProtectKernelTunables = true;
          ProtectControlGroups = true;
          RestrictAddressFamilies = [ "AF_UNIX" ];
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          LockPersonality = true;
          UMask = "0077";
        };

        Install.WantedBy = [ "default.target" ];
      };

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
          StartLimitIntervalSec = 300;
          StartLimitBurst = 10;
        };

        Service = {
          Type = "simple";
          EnvironmentFile = cfg.brokerEnvironmentFile;
          Environment = brokerEnvironment;
          ExecStart = "${dshTokenBroker}/bin/dsh-token-broker";
          Restart = "on-failure";
          RestartSec = 3;
          # Tokio + Hyper with a 1 MiB response cap; the limit leaves room for
          # the runtime and the connection pool.
          MemoryMax = "64M";
          TasksMax = 64;
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = "read-only";
          ReadOnlyPaths = [ "${config.home.homeDirectory}/.dsh" ];
          ProtectKernelTunables = true;
          ProtectControlGroups = true;
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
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
          ExecStartPre = "${waitForTailscale}";
        };

        Install.WantedBy = [ "default.target" ];
      };
    })
  ];
}
