{ config, lib, ... }:

{
  options.services.dshWeb = {
    enable = lib.mkEnableOption "DSH Web as a tailnet-bound systemd user service behind Traefik";

    publicHost = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Browser-facing authority used by Traefik (for example dsh.yqyoi.dev).";
    };

    publicHttps = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether the browser-facing URL is HTTPS.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 30304;
      description = "Port shared by DSH on a loopback address and by the broker on the tailnet address.";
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
      type =
        lib.types.addCheck lib.types.str (
          path:
          lib.hasPrefix "/" path
          && lib.all (
            part:
            !(builtins.elem part [
              ""
              "."
              ".."
            ])
          ) (lib.tail (lib.splitString "/" path))
          && !lib.hasSuffix " " path
          && builtins.match ".*[[:cntrl:]].*" path == null
          && !lib.any (char: lib.hasInfix char path) [
            "*"
            "?"
            "["
            "]"
            "\\"
          ]
        )
        // {
          description = "normalized absolute file path without glob syntax, backslashes, control characters or trailing spaces";
        };
      default = "${config.xdg.configHome}/dsh/broker.env";
      description = ''
        Absolute path to one file containing DSH_BROKER_SECRET. Do not use
        glob syntax: systemd expands patterns in EnvironmentFile.
        If missing, the broker creates a mode 0600 template and stays offline
        until the placeholder is replaced and the service is restarted.
      '';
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

    waitForTailscale = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Wait for the tailnet address before starting the broker.";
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
