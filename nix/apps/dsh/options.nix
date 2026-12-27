{ config, lib, ... }:

let
  # systemd paths must be literals. Only EnvironmentFile escapes percent signs.
  literalFile =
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
    ];

  cfg = config.services.dshWeb;

  # Derived, not an option: only the Web service loads this file.
  keysEnvironmentFile = "${config.xdg.configHome}/llm/keys.env";

  # URL parsers treat a numeric final label as IPv4, not as a DNS name.
  validPublicHost =
    host:
    let
      labels = lib.splitString "." host;
      octet = s: builtins.match "0|[1-9][0-9]{0,2}" s != null && lib.toInt s <= 255;
    in
    if builtins.match "[0-9]+|0[xX][0-9A-Fa-f]*" (lib.last labels) != null then
      lib.length labels == 4 && lib.all octet labels
    else
      lib.all (label: builtins.match "[A-Za-z0-9_-]+" label != null) labels;

  # PrivateTmp isolates these paths between the watcher and the broker.
  inPrivateTmp = path: builtins.match "(/var)?/tmp(/.*)?" path != null;

  # Options the service sets itself, plus the TLS options that would move DSH
  # to HTTPS while the broker connection stays plain HTTP.
  forbiddenExtraArg =
    arg:
    builtins.match "(--(host|port|public-url|trusted-host|tls-cert|tls-key|no-open|help)|-h)(=.*)?" arg
    != null;

  # The generated command ends with --trusted-host, which takes further
  # values, so a bare first extra argument would be absorbed as a trusted host.
  extraArgsStartsWithOption =
    args: args == [ ] || (lib.hasPrefix "--" (lib.head args) && lib.stringLength (lib.head args) > 2);
in
{
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.tokenFile != cfg.brokerEnvironmentFile;
        message = "services.dshWeb.tokenFile and services.dshWeb.brokerEnvironmentFile must be different files.";
      }
      {
        assertion = literalFile keysEnvironmentFile;
        message = "DSH Web needs a literal xdg.configHome path without globs or control characters.";
      }
      {
        assertion = cfg.tokenFile != keysEnvironmentFile;
        message = "services.dshWeb.tokenFile and the Web keys file must be different files.";
      }
      {
        assertion = cfg.brokerEnvironmentFile != keysEnvironmentFile;
        message = "services.dshWeb.brokerEnvironmentFile and the Web keys file must be different files.";
      }
      {
        assertion = !inPrivateTmp cfg.tokenFile;
        message = "services.dshWeb.tokenFile must not be in /tmp or /var/tmp.";
      }
      {
        assertion = validPublicHost cfg.publicHost;
        message = "services.dshWeb.publicHost must be a hostname without a scheme, port or path, or a canonical IPv4 address.";
      }
      {
        assertion = !lib.any forbiddenExtraArg cfg.extraArgs;
        message = "services.dshWeb.extraArgs cannot override the service's network settings, use TLS options, --no-open or request help.";
      }
      {
        assertion = extraArgsStartsWithOption cfg.extraArgs;
        message = "services.dshWeb.extraArgs must start with an option so its first value is not absorbed by --trusted-host.";
      }
      {
        assertion = !lib.any (host: host == "--" || forbiddenExtraArg host) cfg.extraTrustedHosts;
        message = "services.dshWeb.extraTrustedHosts must contain authorities, not service options.";
      }
    ];
  };
  options.services.dshWeb = {
    enable = lib.mkEnableOption "DSH Web as a tailnet-bound systemd user service behind Traefik";

    publicHost = lib.mkOption {
      type = lib.types.str;
      description = "Browser-facing hostname used by Traefik, without a scheme, port or path.";
    };

    publicHttps = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether the browser-facing URL is HTTPS.";
    };

    port = lib.mkOption {
      type = lib.types.ints.between 1 65535;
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
      type =
        lib.types.addCheck lib.types.str (
          path:
          literalFile path
          && !lib.any (char: lib.hasInfix char path) [
            "%"
            "\""
            "'"
            " "
          ]
        )
        // {
          description = "literal absolute token path without spaces, quotes or systemd specifiers";
        };
      default = "${config.home.homeDirectory}/.dsh/web-token";
      description = "0600 file written by the token watcher and read by the broker. Activation creates missing parent directories.";
    };

    brokerEnvironmentFile = lib.mkOption {
      type = lib.types.addCheck lib.types.str literalFile // {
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
      description = "Wait for the tailnet address before starting the broker. When disabled, retry via systemd instead.";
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
