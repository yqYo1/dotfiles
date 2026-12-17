# Every cmd/* flake must pin the same nixpkgs as the root.
{
  lib,
  pkgs,
}:

let
  cmdEntries = builtins.readDir ../../cmd;
  cmdSubflakes = builtins.filter (
    name: cmdEntries.${name} == "directory" && builtins.pathExists (../../cmd + "/${name}/flake.nix")
  ) (builtins.attrNames cmdEntries);
  flakeLock = builtins.fromJSON (builtins.readFile ../../flake.lock);
  rootInputs = flakeLock.nodes.root.inputs;
  rootNixpkgs = flakeLock.nodes.${rootInputs.nixpkgs}.locked;
  subflakeProblems = lib.concatMap (
    name:
    let
      lockPath = ../../cmd + "/${name}/flake.lock";
      subLock =
        if builtins.pathExists lockPath then builtins.fromJSON (builtins.readFile lockPath) else null;
      lockOk =
        subLock != null
        && subLock.nodes ? nixpkgs
        && (subLock.nodes.nixpkgs.locked.narHash or null) == rootNixpkgs.narHash;
      inputLockOk =
        !(builtins.hasAttr name rootInputs)
        || (
          let
            input = flakeLock.nodes.${rootInputs.${name}};
            inputNixpkgs = (input.inputs or { }).nixpkgs or null;
          in
          inputNixpkgs != null
          && (flakeLock.nodes.${inputNixpkgs}.locked.narHash or null) == rootNixpkgs.narHash
        );
    in
    lib.optional (
      !lockOk
    ) "cmd/${name}/flake.lock: nixpkgs does not match the root; run `nix flake update` in cmd/${name}"
    ++ lib.optional (
      builtins.hasAttr name rootInputs && !inputLockOk
    ) "cmd/${name}: root flake.lock maps its nixpkgs to a different revision; run `nix flake lock`"
  ) cmdSubflakes;
in
if subflakeProblems != [ ] then
  throw (
    "subflake inputs are out of sync with the root flake:\n"
    + lib.concatStringsSep "\n" subflakeProblems
  )
else
  pkgs.runCommand "flake-lock-sync" { } "touch $out"
