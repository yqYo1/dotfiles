{ lib, pkgs }:

let
  # Use the real module without evaluating a full Home Manager for each case.
  evaluate =
    overrides:
    (lib.evalModules {
      modules = [
        ./options.nix
        {
          options = {
            assertions = lib.mkOption {
              type = lib.types.listOf lib.types.raw;
              default = [ ];
            };
            home.homeDirectory = lib.mkOption { default = "/home/ci"; };
            xdg.configHome = lib.mkOption { default = "/home/ci/.config"; };
          };
          config.services.dshWeb = {
            enable = true;
            publicHost = "example.com";
          }
          // overrides;
        }
      ];
    }).config;

  check =
    expect: overrides:
    let
      config = evaluate overrides;
      failed = lib.filter (a: !a.assertion) config.assertions;
      # Only port failures should throw. Other rejections must name the expected option.
      portOK = (builtins.tryEval config.services.dshWeb.port).success;
    in
    if expect == "port" then
      !portOK && failed == [ ]
    else if expect == "ok" then
      portOK && failed == [ ]
    else
      portOK && lib.any (a: lib.hasInfix expect a.message) failed;

  args = lib.splitString " ";
  defaults = (evaluate { }).services.dshWeb;
  shared = {
    tokenFile = "/home/ci/shared";
    brokerEnvironmentFile = "/home/ci/shared";
  };
in
assert check "ok" { };
assert defaults.port == 30304;
assert defaults.tokenFile == "/home/ci/.dsh/web-token";
assert defaults.brokerEnvironmentFile == "/home/ci/.config/dsh/broker.env";
assert check "ok" {
  tokenFile = "/home/ci/custom/token";
  brokerEnvironmentFile = "/home/ci/custom/broker.env";
};
assert check "ok" (shared // { enable = false; });
assert check "different files" shared;
assert check "different files" { tokenFile = "/home/ci/.config/llm/keys.env"; };
assert check "different files" { brokerEnvironmentFile = "/home/ci/.config/llm/keys.env"; };
assert check "ok" { tokenFile = "/tmpfoo/token"; };
assert check "ok" { tokenFile = "/var/tmpfoo/token"; };
assert check "ok" { tokenFile = "/home/ci/tmp/token"; };
assert check "must not be in /tmp" { tokenFile = "/tmp"; };
assert check "must not be in /tmp" { tokenFile = "/var/tmp"; };
assert check "must not be in /tmp" { tokenFile = "/tmp/token"; };
assert check "must not be in /tmp" { tokenFile = "/var/tmp/token"; };
assert check "port" { port = 0; };
assert check "ok" { port = 1; };
assert check "ok" { port = 65535; };
assert check "port" { port = 65536; };
assert check "publicHost" { publicHost = "999.999.999.999"; };
assert check "publicHost" { publicHost = "256.1.2.3"; };
assert check "publicHost" { publicHost = "0127.0.0.1"; };
assert check "publicHost" { publicHost = "0x7f.0.0.1"; };
assert check "publicHost" { publicHost = "2.3.4.999999999999999999999999"; };
assert check "ok" { publicHost = "10.0.0.255"; };
assert check "ok" { extraTrustedHosts = [ "other.example" ]; };
assert check "extraTrustedHosts" { extraTrustedHosts = [ "--port=3003" ]; };
assert check "cannot override" { extraArgs = args "--tls-cert c"; };
assert check "cannot override" { extraArgs = args "--tls-key k"; };
assert check "cannot override" { extraArgs = [ "--tls-cert=c" ]; };
assert check "cannot override" { extraArgs = [ "--tls-key=k" ]; };
assert check "cannot override" { extraArgs = [ "--port=3003" ]; };
assert check "cannot override" { extraArgs = [ "--trusted-host=x" ]; };
assert check "must start with an option" { extraArgs = [ "other.example" ]; };
# Only check argument shape here, not whether DSH implements the option.
assert check "ok" { extraArgs = args "--example value"; };
pkgs.runCommand "dsh-web-options" { } ''
  printf 'passed\n' > "$out"
''
