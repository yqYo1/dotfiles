{ config, lib, ... }:

let
  cfg = config.services.dshWeb;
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
}
