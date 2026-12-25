{
  pkgs,
  config,
  profileGuard,
}:

let
  cfg = config.programs.dsh;
  profiles = [
    "web"
    "headless"
  ];
  managed = name: (cfg.templates.${name}.enable or false) || (cfg.profiles.${name}.enable or false);
  preflight = pkgs.writeShellScript "check-dsh-roots" config.home.activation.checkDshRoots.data;
in
# Exercise DSH's composition, not just the patch: unmatched row IDs are warnings.
pkgs.runCommand "dsh-profiles" { nativeBuildInputs = [ pkgs.yq-go ]; } ''
  export HOME="$TMPDIR/home"
  export DSH_HOME="$HOME/.dsh"
  export HOME_MANAGER_BACKUP_EXT=backup
  patch="$DSH_HOME/cordis.patch.yml"
  mkdir -p "$HOME" "$TMPDIR/other"
  ${preflight}
  for root in "$DSH_HOME" "$DSH_HOME/profiles"; do
    ln -s "$TMPDIR/other" "$root"
    if ${preflight} 2>/dev/null; then echo "Accepted symlink: $root" >&2; exit 1; fi
    unlink "$root"
    mkdir "$root"
  done

  # A regular file must not clobber a backup; a managed link must allow a re-switch.
  cp ${config.home.file.".dsh/cordis.patch.yml".source} "$patch"
  touch "$patch.backup"
  if ${preflight} 2>/dev/null; then echo 'Accepted backup collision' >&2; exit 1; fi
  ln -sf ${config.home.file.".dsh/cordis.patch.yml".source} "$patch"
  ${preflight}
  # Reuse the exact stamps from dsh-nix for the pre-switch comparison.
  mkdir -p "$out/stamps"
  ${profileGuard} "$out" 1
  ${config.home.activation.dshProfiles.data}
  while IFS= read -r name; do
    cp "$DSH_HOME/profiles/$name/.dsh-nix-stamp" "$out/stamps/$name"
  done < "$DSH_HOME/.dsh-nix-managed-profiles"

  # DSH would silently synthesize a missing profile during --dump-config.
  for profile in ${pkgs.lib.escapeShellArgs (builtins.filter managed profiles)}; do
    test -s "$DSH_HOME/profiles/$profile/package.json" || {
      echo "Missing managed profile: $profile" >&2
      exit 1
    }
  done

  disabled() {
    echo "Checking $1: $2"
    id="$2" yq -e '
      [.[] | select(.id == strenv(id))] | select(length == 1) | .[0]
      | ((.disabled | tag) == "!!bool" and .disabled == true)
    ' "$1.yml"
  }

  # The shared patch may skip only these Web-only rows in headless.
  touch web.allowed
  printf 'dsh: [%s] patch: entry "%s" not found\n' \
    "$patch" desktop-product-telemetry "$patch" product-analytics "$patch" workspace-controller \
    > headless.allowed
  for profile in ${pkgs.lib.escapeShellArgs profiles}; do
    ${cfg.package}/bin/dsh --profile "$profile" --dump-config > "$profile.yml" 2> diagnostics || {
      cat diagnostics >&2; exit 1
    }
    comm -23 <(sort diagnostics) <(sort "$profile.allowed") > unexpected
    if [[ -s unexpected ]]; then cat unexpected >&2; exit 1; fi
    disabled "$profile" session-telemetry-otel
    disabled "$profile" session-log-deepseek
    disabled "$profile" plugin-package-inventory-deepseek
  done
  disabled web desktop-product-telemetry
  disabled web product-analytics
  echo "Checking web: workspace-controller"
  dataHome=${pkgs.lib.escapeShellArg config.xdg.dataHome} yq -e '
    [.[] | select(.id == "workspace-controller")] | select(length == 1) | .[0]
    | select((has("disabled") | not) or (.disabled | tag) == "!!null" or
             ((.disabled | tag) == "!!bool" and .disabled == false))
    | ((.config.documentsDirectory | tag) == "!!str" and .config.documentsDirectory == strenv(dataHome))
  ' web.yml
  # --dump-config writes the same empty root document as a normal boot.
  web="$DSH_HOME/profiles/web"
  cp "$web/cordis.yml" "$out/cordis.yml"
  if [[ -f $out/stamps/web ]]; then
    mkdir -p next/stamps removed/stamps
    cp "$out/cordis.yml" next/
    cp "$out/cordis.yml" removed/
    touch next/stamps/web
    ${profileGuard} next 0
    ${profileGuard} removed 1
    mkdir "$DSH_HOME/profiles/.web.previous"
    if ${profileGuard} next 0 2>/dev/null; then echo 'Accepted stale backup' >&2; exit 1; fi
    rmdir "$DSH_HOME/profiles/.web.previous"
    printf '\n# local edit\n' >> "$web/cordis.patch.yml"
    ${profileGuard} "$out" 1
    if ${profileGuard} next 0 2>/dev/null; then echo 'Accepted edited profile' >&2; exit 1; fi
    if ${profileGuard} removed 1 2>/dev/null; then echo 'Accepted edited orphan' >&2; exit 1; fi
  fi
''
