{ pkgs, config }:

# Exercise DSH's composition, not just the patch: unmatched row IDs are warnings.
pkgs.runCommand "dsh-profiles" { nativeBuildInputs = [ pkgs.yq-go ]; } ''
  export HOME="$TMPDIR/home"
  export DSH_HOME="$HOME/.dsh"
  mkdir -p "$DSH_HOME"
  ln -s ${config.home.file.".dsh/cordis.patch.yml".source} "$DSH_HOME/cordis.patch.yml"
  ${config.home.activation.dshProfiles.data}

  disabled() {
    echo "Checking $1: $2"
    id="$2" yq -e '.[] | select(.id == strenv(id)) | .disabled == true' "$1.yml"
  }

  for profile in web headless; do
    ${config.programs.dsh.package}/bin/dsh --profile "$profile" --dump-config > "$profile.yml"
    disabled "$profile" session-telemetry-otel
    disabled "$profile" session-log-deepseek
    disabled "$profile" plugin-package-inventory-deepseek
  done
  disabled web desktop-product-telemetry
  disabled web product-analytics
  dataHome=${pkgs.lib.escapeShellArg config.xdg.dataHome} yq -e '
    .[] | select(.id == "workspace-controller") | .config.documentsDirectory == strenv(dataHome)
  ' web.yml
  touch "$out"
''
