{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.dshWeb;
  helpers = import ./helpers.nix { inherit config lib pkgs; };
in
{
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.host != "";
        message = "services.dshWeb.host must be set to a concrete local tailnet IP.";
      }
      {
        assertion = cfg.publicHost != "";
        message = "services.dshWeb.publicHost must be set to the browser-facing FQDN.";
      }
    ];

    systemd.user.services.dsh-web = {
      Unit = {
        Description = "DeepSeek Harness Web";
        After = [ "network-online.target" ];
        Wants = [ "network-online.target" ];
        StartLimitIntervalSec = 300;
        StartLimitBurst = 10;
      };

      Service = {
        Type = "simple";
        ExecStart = lib.escapeShellArgs helpers.dshArgs;
        WorkingDirectory = "%h";
        Environment = [
          "DSH_HOME=%h/.dsh"
          "PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin:/usr/local/bin:/usr/bin:/bin"
        ];
        Restart = "on-failure";
        RestartSec = 5;
        TimeoutStopSec = 30;
      }
      // lib.optionalAttrs cfg.waitForTailscale {
        ExecStartPre = "${helpers.waitForTailscale}";
      };

      Install.WantedBy = [ "default.target" ];
    };
  };
}
