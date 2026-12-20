{
  lib,
  pkgs,
  machines,
  configuration,
}:
let
  resolve =
    files:
    import ../base/machines.nix {
      inherit lib;
      machines = files;
    };
  fixture = ./fixtures/server.nix;
  hosts = resolve [ fixture ];
  evaluate =
    modules:
    (lib.evalModules {
      modules = [
        {
          options.programs.nh.clean.dates = lib.mkOption { type = lib.types.str; };
          options.services.dshWeb.port = lib.mkOption {
            type = lib.types.port;
            default = 30304;
          };
          config.programs.nh.clean.dates = lib.mkDefault "weekly";
        }
      ]
      ++ modules;
    }).config;
  dates = modules: (evaluate modules).programs.nh.clean.dates;
  conflict = hosts.server-a ++ [ { programs.nh.clean.dates = lib.mkOverride 900 "monthly"; } ];
  select = import ../base/select-home.nix {
    inherit lib;
    default = "common";
    targets = lib.mapAttrs (name: _: name) hosts;
  };
in
assert builtins.all (host: builtins.isString (configuration host).activationPackage.drvPath) (
  builtins.attrNames machines
);
assert
  !(builtins.tryEval (resolve [
    fixture
    fixture
  ])).success;
assert dates [ ] == "weekly";
assert dates hosts.server-a == "daily";
assert (evaluate hosts.server-b).services.dshWeb.port == 31080;
assert evaluate hosts.server-a == evaluate hosts.server-b;
assert !(builtins.tryEval (dates conflict)).success;
assert dates (conflict ++ [ { programs.nh.clean.dates = "hourly"; } ]) == "hourly";
pkgs.runCommand "machine-configs" { } ''
  resolve() (
    ${select}
    echo "$target"
  )
  uname() { echo server-a.example.org; }
  test "$(resolve)" = server-a
  test "$(resolve --host server-b)" = server-b
  test "$(resolve --default)" = common
  if resolve --host unknown; then exit 1; fi
  uname() { echo unknown; }
  test "$(resolve)" = common
  touch "$out"
''
