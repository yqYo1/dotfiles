# Every cmd/* flake must be declared with the same nixpkgs and lock as the root.
{
  lib,
  pkgs,
  inputs,
}:

let
  cmdEntries = builtins.readDir ../../cmd;
  cmdSubflakes = builtins.filter (
    name: cmdEntries.${name} == "directory" && builtins.pathExists (../../cmd + "/${name}/flake.nix")
  ) (builtins.attrNames cmdEntries);
  flakeLock = builtins.fromJSON (builtins.readFile ../../flake.lock);
  rootNixpkgs = flakeLock.nodes.${flakeLock.nodes.root.inputs.nixpkgs}.locked;
  subflakeProblems = lib.concatMap (
    name:
    let
      declared = inputs.${name} or null;
      lockPath = ../../cmd + "/${name}/flake.lock";
      subLock =
        if builtins.pathExists lockPath then builtins.fromJSON (builtins.readFile lockPath) else null;
      followsOk =
        declared != null
        && declared.inputs ? nixpkgs
        && declared.inputs.nixpkgs.outPath == inputs.nixpkgs.outPath;
      lockOk =
        subLock != null
        && subLock.nodes ? nixpkgs
        && (subLock.nodes.nixpkgs.locked.narHash or null) == rootNixpkgs.narHash;
    in
    lib.optional (
      !followsOk
    ) "cmd/${name}: declare it in flake.nix as an input with `inputs.nixpkgs.follows = \"nixpkgs\"`"
    ++ lib.optional (
      !lockOk
    ) "cmd/${name}/flake.lock: nixpkgs does not match the root; run `nix flake update` in cmd/${name}"
  ) cmdSubflakes;
in
if subflakeProblems != [ ] then
  throw (
    "subflake inputs are out of sync with the root flake:\n"
    + lib.concatStringsSep "\n" subflakeProblems
  )
else
  pkgs.runCommand "flake-lock-sync" { } "touch $out"
