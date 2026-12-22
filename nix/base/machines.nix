{ lib, machines }:

let
  expand =
    {
      hosts,
      features ? [ ],
      settings ? { },
    }:
    if !builtins.isList hosts || hosts == [ ] then
      throw "Each machine configuration needs a non-empty hosts list"
    else
      map (host: lib.nameValuePair host (features ++ [ settings ])) hosts;
  register =
    configs: entry:
    let
      host = entry.name;
    in
    if !builtins.isString host || builtins.match "[a-zA-Z0-9][a-zA-Z0-9_-]*" host == null then
      throw "Expected a short hostname (letters, digits, underscores and hyphens)"
    else if builtins.hasAttr host configs then
      throw "Duplicate machine assignment for ${host}"
    else
      configs // { ${host} = entry.value; };
in
lib.foldl' register { } (lib.concatMap (file: expand (import file)) machines)
