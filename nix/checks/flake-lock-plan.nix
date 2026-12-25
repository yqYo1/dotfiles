# Evaluate with --file during updates, so newly created, untracked locks
# are visible before the flake's Git source filter would include them.
let
  readLock = path: builtins.fromJSON (builtins.readFile path);
  resolveLock =
    path: lock:
    let
      fail = message: throw "${path}: ${message}";
      root = lock.root or (fail "missing root node name");
      node = name: lock.nodes.${name} or (fail "missing node '${name}'");
      # A follows path always starts at this lock's root, even inside another path.
      input =
        seen: name: key:
        let
          ref = (node name).inputs.${key} or (fail "missing input '${key}' on '${name}'");
        in
        if builtins.isString ref then
          builtins.seq (node ref) ref
        else if !(builtins.isList ref && ref != [ ] && builtins.all builtins.isString ref) then
          fail "invalid reference for '${name}.${key}'"
        else if builtins.elem ref seen then
          fail "cyclic follows path ${builtins.toJSON ref}"
        else
          builtins.foldl' (input (seen ++ [ ref ])) root ref;
      nixpkgs = name: input [ ] name "nixpkgs";
      locked = name: (node name).locked or (fail "missing locked data for '${name}'");
      hash = name: (locked name).narHash or (fail "missing narHash for '${name}'");
    in
    {
      inherit
        root
        nixpkgs
        locked
        hash
        ;
      resolve = input [ ] root;
      hasInput = name: (node root).inputs ? ${name};
    };

  root = resolveLock "flake.lock" (readLock ../../flake.lock);
  entries = builtins.readDir ../../cmd;
  subflakes = builtins.filter (
    name: entries.${name} == "directory" && builtins.pathExists (../../cmd + "/${name}/flake.nix")
  ) (builtins.attrNames entries);
  entry =
    name:
    let
      path = "cmd/${name}/flake.lock";
      file = ../../. + "/${path}";
      child =
        if builtins.pathExists file then
          resolveLock path (readLock file)
        else
          throw "${path}: missing lock";
      node = child.nixpkgs child.root;
    in
    {
      inherit name path node;
      ownNarHash = child.hash node;
      rootChildNarHash =
        if root.hasInput name then root.hash (root.nixpkgs (root.resolve name)) else null;
    };
in
{
  inherit resolveLock;
  plan = {
    locked = root.locked (root.nixpkgs root.root);
    subflakes = map entry subflakes;
  };
}
