{
  config,
  lib,
  pkgs,
  jobRun,
  ...
}:

let
  cfg = config.myConfig.modules.nexus-backup;
  username = config.myConfig.modules.users.username;
  homeDir = config.myConfig.modules.users.homeDir;
  stateBackup = pkgs.writeShellApplication {
    name = "state-backup";
    runtimeInputs = [
      pkgs.age
      pkgs.zstd
      pkgs.sqlite
      pkgs.gnutar
      pkgs.findutils
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      recipients=(${lib.escapeShellArgs cfg.recipients})
      paths=(${lib.escapeShellArgs cfg.paths})
      out=/var/lib/nexus-backup
      keep_days=35
      excludes=()
      zstd_args=(-19 -T0)
      ledger_dbs=()
      ${builtins.readFile ./state-backup.sh}'';
  };
in
{
  options.myConfig.modules.nexus-backup = {
    enable = lib.mkEnableOption "nexus state-backup: nightly zstd+age encrypted ledger dumps and state archives in /var/lib/nexus-backup";
    recipients = lib.mkOption {
      type = lib.types.nonEmptyListOf lib.types.str;
      description = "age public recipients; nexus holds none of the matching identities";
    };
    paths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "${homeDir}/.local/state/agents"
        "${homeDir}/.claude/projects"
        "${homeDir}/.codex/sessions"
        "${homeDir}/.local/state/north"
      ];
      description = "State paths archived daily (incremental) and weekly (full); missing paths are skipped";
    };
  };
  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ stateBackup ];
    systemd = {
      services.state-backup = {
        description = "Encrypted nexus state backup (ledger dumps and state archives)";
        restartIfChanged = false;
        stopIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          User = username;
          StateDirectory = "nexus-backup";
          StateDirectoryMode = "0700";
          Nice = 19;
          IOSchedulingClass = "idle";
          IOSchedulingPriority = 7;
          CPUWeight = 1;
          ExecStart = jobRun "state-backup" "${stateBackup}/bin/state-backup";
        };
      };
      timers.state-backup = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*-*-* 19:00:00";
          Persistent = true;
        };
      };
    };
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (action.id == 'org.freedesktop.systemd1.manage-units' && subject.user == '${username}' &&
            action.lookup('unit') == 'state-backup.service' && action.lookup('verb') == 'start') {
          return polkit.Result.YES;
        }
      });

    '';
  };
}
