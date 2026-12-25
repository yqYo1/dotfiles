{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.dsh;

  # dsh-nix checks these roots only after Home Manager has linked the patch.
  dshRootsGuard = ''
    for dshRoot in "$HOME/.dsh" "$HOME/.dsh/profiles"; do
      if [[ -L "$dshRoot" || ( -e "$dshRoot" && ! -d "$dshRoot" ) ]]; then
        echo "programs.dsh: expected a real directory or no entry at $dshRoot" >&2
        exit 1
      fi
    done

    # HM skips the backup collision check for identical files and dangling
    # backup symlinks, but its linker still moves the original over the backup.
    dshPatch="$HOME/.dsh/cordis.patch.yml"
    if [[ ! -L "$dshPatch" && -f "$dshPatch" && -n "''${HOME_MANAGER_BACKUP_EXT:-}" &&
          -z "''${HOME_MANAGER_BACKUP_COMMAND:-}" && -z "''${HOME_MANAGER_BACKUP_OVERWRITE:-}" ]]; then
      dshBackup="$dshPatch.$HOME_MANAGER_BACKUP_EXT"
      if [[ -e "$dshBackup" || -L "$dshBackup" ]]; then
        echo "programs.dsh: move the existing backup aside first: $dshBackup" >&2
        exit 1
      fi
    fi
  '';

  profileGuard = pkgs.writeShellScript "check-dsh-profile-changes" ''
    export PATH=${
      lib.makeBinPath [
        pkgs.diffutils
        pkgs.gnugrep
        pkgs.rsync
      ]
    }
    ${builtins.readFile ./check-profile-changes.sh}
  '';
  checkedProfiles = import ./check-profiles.nix { inherit pkgs config profileGuard; };

  disable = id: {
    inherit id;
    disabled = true;
  };
in
{
  programs.dsh = {
    enable = true;

    # Use the home layer: changing a template would replace the profile and its UI edits.
    homePatchesFile = pkgs.writeText "dsh-defaults.yml" (
      builtins.toJSON [
        # DSH_TELEMETRY_DISABLED alone leaves both model request extensions active.
        (disable "session-telemetry-otel")
        (disable "session-log-deepseek")
        (disable "plugin-package-inventory-deepseek")
        (disable "desktop-product-telemetry")
        (disable "product-analytics")
        {
          id = "workspace-controller";
          # DSH creates deepseek-harness/default-workspace below this parent on first use.
          config.documentsDirectory = config.xdg.dataHome;
        }
      ]
    );
  };

  # Fail closed if the patch is forced to null while DSH is enabled.
  assertions = lib.optional cfg.enable {
    assertion = cfg.homePatchesFile != null;
    message = "programs.dsh.homePatchesFile must not be null while DSH is enabled";
  };

  home.checks = lib.optional cfg.enable checkedProfiles;

  home.activation.checkDshProfiles = lib.mkIf cfg.enable (
    lib.hm.dag.entryBetween [ "writeBoundary" ] [ "checkDshRoots" ] ''
      ${profileGuard} ${checkedProfiles} ${if cfg.removeOrphanProfiles then "1" else "0"}
    ''
  );

  home.activation.checkDshRoots = lib.mkIf cfg.enable (
    lib.hm.dag.entryBefore [ "checkLinkTargets" "writeBoundary" ] dshRootsGuard
  );
}
