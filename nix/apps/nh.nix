{
  config,
  lib,
  pkgs,
  ...
}:

{
  programs.nh = {
    enable = lib.mkDefault true;
    clean = {
      enable = lib.mkDefault true;
      dates = lib.mkDefault "weekly";
      extraArgs = lib.mkDefault "--keep-since 30d --keep-one --optimise";
    };
  };

  # `nh` shells out to `nix`, but systemd user services run with the user
  # manager's environment, which has no Nix on PATH: the weekly cleanup fails
  # instantly. Give the generated unit an explicit PATH.
  systemd.user.services.nh-clean =
    lib.mkIf (config.programs.nh.enable && config.programs.nh.clean.enable)
      {
        Service.Environment = [
          "PATH=${pkgs.nix}/bin:/usr/bin:/bin"
        ];
      };
}
