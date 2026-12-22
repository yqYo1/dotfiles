{
  lib,
  default,
  targets,
}:
''
  target=${lib.escapeShellArg default}
  explicit=false
  case "''${1-}" in
    --default) host=; shift ;;
    --host) host=''${2:?expected a short hostname}; explicit=true; shift 2 ;;
    *) host=$(uname -n); host=''${host%%.*} ;;
  esac
  case "$host" in
    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        host: name: "${lib.escapeShellArg host}) target=${lib.escapeShellArg name} ;;"
      ) targets
    )}
    *) if $explicit; then printf 'Unknown host: %s\n' "$host" >&2; exit 2; fi ;;
  esac
''
