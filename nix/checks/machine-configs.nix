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
  fixture = ./fixtures/shared.nix;
  hosts = resolve [ fixture ];
  evalDshWeb =
    modules:
    lib.evalModules {
      modules = [
        ../apps/dsh/options.nix
        ../apps/dsh/service.nix
        # This fixture checks option merging. check-web-options evaluates the assertions.
        { options.assertions = lib.mkOption { type = lib.types.listOf lib.types.raw; }; }
      ]
      ++ modules;
    };
  dshWeb = modules: (evalDshWeb modules).config.services.dshWeb;
  featureHost = (evalDshWeb [ ../features/dsh-web.nix ]).options.services.dshWeb.publicHost;
  matchesFixture =
    modules:
    let
      web = dshWeb modules;
    in
    web.enable && web.port == 31080 && web.publicHost == "dsh.example.test";
  conflict = hosts.server-a ++ [ { services.dshWeb.enable = lib.mkOverride 900 false; } ];
  select = import ../base/select-home.nix {
    inherit lib;
    default = "common";
    targets = lib.mapAttrs (name: _: name) hosts;
  };
in
assert builtins.all (host: builtins.isString (configuration host).activationPackage.drvPath) (
  builtins.attrNames machines
);
assert !(builtins.tryEval (resolve [ ./fixtures/bad-features.nix ])).success;
assert
  !(builtins.tryEval (resolve [
    fixture
    fixture
  ])).success;
assert !(dshWeb [ ]).enable;
assert !featureHost.isDefined && !(featureHost ? default);
assert matchesFixture hosts.server-a;
assert matchesFixture hosts.server-b;
assert !(builtins.tryEval (dshWeb conflict).enable).success;
assert !(dshWeb (conflict ++ [ { services.dshWeb.enable = false; } ])).enable;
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
