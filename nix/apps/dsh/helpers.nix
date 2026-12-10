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

  ip = "${pkgs.iproute2}/bin/ip";
  familyFlag = if cfg.tailscaleFamily == "ipv6" then "-6" else "-4";
  inetName = if cfg.tailscaleFamily == "ipv6" then "inet6" else "inet";

  tailscaleAddress = pkgs.writeShellScript "dsh-tailscale-address" ''
    set -eu
    ${ip} ${familyFlag} -o addr show dev ${lib.escapeShellArg cfg.tailscaleInterface} \
      | ${pkgs.gawk}/bin/awk -v family=${inetName} '$3 == family && $4 !~ /^fe80:/ { print $4 }' \
      | ${pkgs.coreutils}/bin/cut -d/ -f1 \
      | ${pkgs.coreutils}/bin/head -n 1
  '';
in
{
  inherit publicUrl trustedHosts tailscaleAddress;

  waitForTailscale = pkgs.writeShellScript "dsh-wait-tailscale" ''
    set -eu
    tries=0
    while [ "$tries" -lt 60 ]; do
      if [ -n "$(${tailscaleAddress})" ]; then
        exit 0
      fi
      tries=$((tries + 1))
      sleep 1
    done
    echo "dsh-web: ${cfg.tailscaleInterface} has no ${cfg.tailscaleFamily} address" >&2
    exit 1
  '';

  brokerEnvironment = [
    "DSH_PUBLIC_HOST=${cfg.publicHost}"
    "DSH_UPSTREAM=http://127.0.0.1:${toString cfg.port}"
    "DSH_TOKEN_FILE=${cfg.tokenFile}"
    "DSH_BROKER_PORT=${toString cfg.brokerPort}"
    "DSH_PUBLIC_HTTPS=${if cfg.publicHttps then "1" else "0"}"
  ];
}
