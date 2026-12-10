{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.dshWeb;

  publicScheme = if cfg.publicHttps then "https" else "http";
  publicUrl = "${publicScheme}://${cfg.publicHost}/";
  trustedHosts = [ cfg.publicHost ] ++ cfg.extraTrustedHosts;
in
{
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
}
