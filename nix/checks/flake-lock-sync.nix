# Check both the standalone lock and the root's view of each command.
{ lib, pkgs }:
let
  inherit (import ./flake-lock-plan.nix) plan resolveLock;
  fixture = resolveLock "fixture" (
    builtins.fromJSON (builtins.readFile ./fixtures/flake-lock-sync/resolver.json)
  );
  problems = lib.concatMap (
    child:
    lib.optional (
      child.ownNarHash != plan.locked.narHash
    ) "${child.path}: nixpkgs does not match the root; update cmd/${child.name}"
    ++ lib.optional (
      child.rootChildNarHash != null && child.rootChildNarHash != plan.locked.narHash
    ) "flake.lock: refresh the nixpkgs mapping for ${child.name}"
  ) plan.subflakes;
in
assert fixture.resolve "nixpkgs" == "nixpkgs_9";
assert fixture.nixpkgs (fixture.resolve "sub") == "nixpkgs_9";
assert !(builtins.tryEval (fixture.resolve "loop")).success;
assert !(builtins.tryEval (fixture.resolve "missing")).success;
if problems != [ ] then
  throw "subflake inputs are out of sync with the root flake:\n${lib.concatStringsSep "\n" problems}"
else
  pkgs.runCommand "flake-lock-sync" { } "touch $out"
