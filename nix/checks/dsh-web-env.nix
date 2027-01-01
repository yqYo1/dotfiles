{
  lib,
  pkgs,
  enabled,
}:

let
  # Keep the test file in the builder and exercise literal spaces and percent signs.
  extended = enabled.extendModules {
    modules = [ { xdg.configHome = lib.mkForce "/proc/self/fd/9/private %d path"; } ];
  };
  inherit (extended.config.systemd.user) services;
  web = services.dsh-web;
  init = services.dsh-web-env;
  initCommand = lib.head init.Service.ExecStart;
  activation = extended.config.home.activation.ensureDshWebKeysFile;
  file = "${extended.config.xdg.configHome}/llm/keys.env";
  pathEnv = lib.filter (lib.hasPrefix "PATH=") web.Service.Environment;
in
assert init.Service.Type == "oneshot" && !(init.Service.RemainAfterExit or false);
assert lib.length init.Service.ExecStart == 1;
assert builtins.elem "dsh-web-env.service" web.Unit.Requires;
assert builtins.elem "dsh-web-env.service" web.Unit.After;
assert web.Service.EnvironmentFile == "-/proc/self/fd/9/private %%d path/llm/keys.env";
assert
  services.dsh-token-broker.Service.EnvironmentFile == "/proc/self/cwd/private %%d path/broker.env";
assert !(services.dsh-token-watch.Service ? EnvironmentFile);
assert !(init.Service ? EnvironmentFile);
assert builtins.elem "writeBoundary" activation.after;
assert builtins.elem "reloadSystemd" activation.before;
assert lib.trim activation.data == "run ${initCommand}";
assert
  pathEnv == [
    "PATH=${extended.config.home.profileDirectory}/bin:/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/usr/local/bin:/usr/bin:/bin"
  ];
pkgs.runCommand "dsh-web-env" { } ''
  set -eu
  file=${lib.escapeShellArg file}
  dir=${lib.escapeShellArg (builtins.dirOf file)}
  # Unlike /proc/self/cwd, this path stays fixed as mkdir -p changes directories.
  exec 9<.
  test ! -e "$file"
  ${initCommand}
  test -f "$file"
  test ! -s "$file"
  test "$(stat -c %a "$dir")" = 700
  test "$(stat -c %a "$file")" = 600

  # Editing the file is the user's responsibility. Do not evaluate or touch it.
  printf '%s\n' 'SAMPLE=$(touch unexpected)' > fixture
  cp fixture "$file"
  chmod 640 "$file"
  touch -d @1000000000 "$file"
  ${initCommand}
  cmp fixture "$file"
  test "$(stat -c '%Y %a' "$file")" = '1000000000 640'
  test ! -e unexpected

  rm "$file"
  ${initCommand}
  test -f "$file"
  test ! -s "$file"
  rm "$file"
  ln -s missing "$file"
  if ${initCommand}; then exit 1; fi
  test -L "$file"
  test ! -e "$dir/missing"
  rm "$file"
  cp fixture "$dir/../broker.env"
  ln -s ../broker.env "$file"
  if ${initCommand}; then exit 1; fi
  cmp fixture "$dir/../broker.env"
  rm "$file"
  mkdir "$file"
  if ${initCommand}; then exit 1; fi
  test -d "$file"
  printf 'passed\n' > "$out"
''
