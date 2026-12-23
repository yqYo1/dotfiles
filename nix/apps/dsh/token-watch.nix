{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.dshWeb;
  helpers = import ./helpers.nix { inherit config lib pkgs; };

  tokenWatch = pkgs.writeShellApplication {
    name = "dsh-token-watch";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnused
      pkgs.systemd
    ];
    text = ''
      readonly DSH_TOKEN_GUARD=${helpers.tokenBrokerGuard}
    ''
    + builtins.readFile ./token-watch.sh;
  };
in
{
  config = lib.mkIf cfg.enable {
    systemd.user.services.dsh-token-watch = {
      Unit = {
        Description = "Capture the DSH Web launch token";
        After = [ "dsh-web.service" ];
        PartOf = [ "dsh-web.service" ];
        BindsTo = [ "dsh-web.service" ];
        StartLimitIntervalSec = 300;
        StartLimitBurst = 10;
      };

      Service = {
        Type = "simple";
        ExecStart = "${tokenWatch}/bin/dsh-token-watch";
        Environment = [
          "DSH_UNIT=dsh-web.service"
          "DSH_TOKEN_FILE=${cfg.tokenFile}"
        ];
        Restart = "always";
        RestartSec = 2;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = "read-only";
        ReadWritePaths = [ (builtins.dirOf cfg.tokenFile) ];
        ProtectKernelTunables = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [ "AF_UNIX" ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        LockPersonality = true;
        UMask = "0077";
      };

      Install.WantedBy = [ "default.target" ];
    };
  };
}
