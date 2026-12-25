{
  config,
  lib,
  pkgs,
  jobRun,
  northBin,
  unitPath,
  ...
}:

let
  cfg = config.myConfig.modules.agent-runtime-update;
  homeDir = config.myConfig.modules.users.homeDir;
  username = config.myConfig.modules.users.username;
in
{
  options.myConfig.modules.agent-runtime-update = {
    enable = lib.mkEnableOption "Twice-daily Claude Code updates to the newest release";
    watch = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Hosts this host checks after its own update; one that failed its update or is more than a day behind the newest release fails the unit, so update-notify alerts this desktop";
    };
  };
  config = lib.mkIf cfg.enable {
    home-manager.users.${username} = _: {
      systemd.user = {
        services.agent-runtime-update = {
          Unit = {
            Description = "Twice-daily Claude Code updates to the newest release";
            OnFailure = [ "update-notify@%N.service" ];
            X-SwitchMethod = "keep-old";
          };
          Service = {
            Slice = "agent.slice";
            Type = "oneshot";
            TimeoutStartSec = "1h";
            Environment = [
              "PATH=${unitPath}:${
                lib.makeBinPath [
                  pkgs.bash
                  pkgs.coreutils
                  pkgs.curl
                  pkgs.git
                  pkgs.gh
                  pkgs.jq
                  pkgs.openssh
                  pkgs.zstd
                  pkgs.gnutar
                  pkgs.gzip
                  pkgs.util-linux
                  pkgs.libnotify
                  pkgs.systemd
                ]
              }"
            ];
            ExecStart = [
              (jobRun "agent-runtime-update" "${northBin}/north runtime claude latest")
            ]
            ++ lib.optional (cfg.watch != [ ]) (
              jobRun "agent-runtime-behind" "${homeDir}/.local/share/firn/bin/agent-runtime-behind ${lib.escapeShellArgs cfg.watch}"
            );
          };
        };
        timers.agent-runtime-update = {
          Unit.Description = "Twice-daily Claude Code updates to the newest release";
          Timer = {
            OnCalendar = [
              "02:00"
              "13:00"
            ];
            Persistent = true;
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };
    };
  };
}
