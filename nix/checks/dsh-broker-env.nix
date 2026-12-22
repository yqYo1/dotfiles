{
  lib,
  pkgs,
  enabled,
}:

let
  inherit (enabled.config.systemd.user) services;
  broker = services.dsh-token-broker;
  init = services.dsh-token-broker-env;
  initCommand = lib.head init.Service.ExecStart;
  path = enabled.config.services.dshWeb.brokerEnvironmentFile;
  checkPath = enabled.options.services.dshWeb.brokerEnvironmentFile.type.check;
  invalidPaths = [
    "relative.env"
    "/"
    "/dir/"
    "/dir//broker.env"
    "/dir/./broker.env"
    "/dir/../broker.env"
    "/dir/config[ab].env"
    "/dir/key].env"
    "/glob*/broker.env"
    "/dir/broker?.env"
    "/dir/foo\\bar.env"
    "/dir/foo\rbar.env"
    "/dir/foo\nbar.env"
    "/dir/foo\tbar.env"
    "/dir/broker.env "
  ];
in
assert checkPath path && checkPath "/home/ci/.config/dsh/broker.env";
assert lib.all (file: !checkPath file) invalidPaths;
assert init.Service.Type == "oneshot";
assert lib.length init.Service.ExecStart == 1;
assert builtins.elem "dsh-token-broker-env.service" broker.Unit.Requires;
assert builtins.elem "dsh-token-broker-env.service" broker.Unit.After;
assert init.Unit.StartLimitIntervalSec == broker.Unit.StartLimitIntervalSec;
assert init.Unit.StartLimitBurst == broker.Unit.StartLimitBurst;
assert builtins.elem "DSH_BROKER_SECRET=" broker.Service.Environment;
assert broker.Service.EnvironmentFile == "/proc/self/cwd/private %%d path/broker.env";
assert lib.hasSuffix " --check-secret" broker.Service.ExecCondition;
pkgs.runCommand "dsh-broker-env" { } ''
  set -eu
  file=${lib.escapeShellArg path}
  test ! -e "$file"
  ${initCommand}
  test "$(stat -c %a "$file")" = 600
  cmp "$file" ${../../cmd/dsh-token-broker/broker.env.example}

  # Pass only the template assignment, never source an EnvironmentFile as shell.
  assignment=$(grep '^DSH_BROKER_SECRET=' "$file")
  test "$assignment" = 'DSH_BROKER_SECRET=replace-here'
  status=0
  env -i "$assignment" ${broker.Service.ExecCondition} 2>error || status=$?
  test "$status" = 1
  grep -qF DSH_BROKER_SECRET error

  configured='DSH_BROKER_SECRET=test-only-nonhex-fixture'
  printf '%s\n' "$configured" > "$file"
  ${initCommand}
  assignment=$(<"$file")
  test "$assignment" = "$configured"
  env -i "$assignment" ${broker.Service.ExecCondition}
  printf 'passed\n' > "$out"
''
