{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.dshWeb;

  keysEnvironmentFile = "${config.xdg.configHome}/llm/keys.env";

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
  # Resolve missing leaves too: the environment file can be a dangling symlink.
  tokenBrokerGuard = pkgs.writeShellScript "dsh-token-broker-guard" ''
    set -eu
    resolve() {
      ${pkgs.coreutils}/bin/realpath -m -- "$1" 2>/dev/null || {
        echo 'dsh-web: cannot resolve the token, broker or Web keys path' >&2
        exit 1
      }
    }
    token_file="''${1:?}"
    broker_file=${lib.escapeShellArg cfg.brokerEnvironmentFile}
    token_canon=$(resolve "$token_file")
    broker_canon=$(resolve "$broker_file")
    if [[ "$token_canon" == "$broker_canon" || "$token_file" -ef "$broker_file" ]]; then
      echo 'dsh-web: tokenFile and brokerEnvironmentFile must refer to different files' >&2
      exit 1
    fi
    keys_file=${lib.escapeShellArg keysEnvironmentFile}
    keys_canon=$(resolve "$keys_file")
    if [[ "$token_canon" == "$keys_canon" || "$token_file" -ef "$keys_file" ]]; then
      echo 'dsh-web: tokenFile and the Web keys file must refer to different files' >&2
      exit 1
    fi
    if [[ "$broker_canon" == "$keys_canon" || "$broker_file" -ef "$keys_file" ]]; then
      echo 'dsh-web: brokerEnvironmentFile and the Web keys file must refer to different files' >&2
      exit 1
    fi
    # A rename replaces a leaf symlink, so check its directory independently.
    parent=$(resolve "''${token_file%/*}/")
    for path in "$parent" "$token_canon"; do
      case "$path" in
        /tmp | /tmp/* | /var/tmp | /var/tmp/*)
          echo 'dsh-web: tokenFile must be outside private temporary directories' >&2
          exit 1 ;;
      esac
    done
  '';
in
{
  inherit
    keysEnvironmentFile
    publicUrl
    trustedHosts
    tailscaleAddress
    tokenBrokerGuard
    ;

  waitForTailscale = pkgs.writeShellScript "dsh-wait-tailscale" ''
    set -eu
    tries=0
    while [ "$tries" -lt 60 ]; do
      if [ -n "$(${tailscaleAddress})" ]; then
        exit 0
      fi
      tries=$((tries + 1))
      ${pkgs.coreutils}/bin/sleep 1
    done
    echo "dsh-web: ${cfg.tailscaleInterface} has no ${cfg.tailscaleFamily} address" >&2
    exit 1
  '';

  brokerEnvironment = [
    "DSH_PUBLIC_HOST=${cfg.publicHost}"
    "DSH_TOKEN_FILE=${cfg.tokenFile}"
    "DSH_PUBLIC_HTTPS=${if cfg.publicHttps then "1" else "0"}"
  ];
}
