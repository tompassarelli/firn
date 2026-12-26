{
  config,
  lib,
  pkgs,
  jobRun,
  ...
}:

let
  cfg = config.myConfig.modules.home-backup-weekly;
  box =
    if cfg.storageBox != null then
      cfg.storageBox
    else
      {
        host = "";
        port = 0;
        user = "";
        keyFile = "";
      };
  username = config.myConfig.modules.users.username;
  homeDir = config.myConfig.modules.users.homeDir;
  northData = "${homeDir}/code/north-data";
  description = "home-backup-weekly: weekly zstd+age encrypted copy of personal folders, unpushed repository work and north's history, sent to the Storage Box only";
  collect = pkgs.writeShellApplication {
    name = "home-backup-weekly-collect-repos";
    runtimeInputs = [
      pkgs.git
      pkgs.gnutar
      pkgs.findutils
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.gnused
      pkgs.gawk
    ];
    text = builtins.readFile ./collect-repos.sh;
  };
  backup = pkgs.writeShellApplication {
    name = "home-backup-weekly";
    runtimeInputs = [
      pkgs.age
      pkgs.zstd
      pkgs.sqlite
      pkgs.gnutar
      pkgs.findutils
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.openssh
    ];
    excludeShellChecks = [
      "SC2034"
      "SC2154"
    ];
    text = ''
      out=${homeDir}/backups/weekly
      keep=${toString cfg.keep}
      recipients=(${lib.escapeShellArgs cfg.recipients})
      box_host=${box.host}
      box_port=${toString box.port}
      box_user=${box.user}
      box_key=${box.keyFile}
      collect=${collect}/bin/home-backup-weekly-collect-repos
      repos_root=${homeDir}/code
      graph_db=${northData}/graph.db
      sets=(${lib.escapeShellArgs (lib.attrNames cfg.folders)} repos north_graph)
      tar_excludes=(${lib.escapeShellArgs (map (p: "--exclude=${p}") cfg.excludes)})
      ${
        lib.concatStrings (
          lib.mapAttrsToList (n: paths: "${n}=(${lib.escapeShellArgs paths})\n") cfg.folders
        )
      }repos=()
      north_graph=()
      ${builtins.readFile ./backup.sh}'';
  };
in
{
  options.myConfig.modules.home-backup-weekly = {
    enable = lib.mkEnableOption description;
    recipients = lib.mkOption {
      type = lib.types.nonEmptyListOf lib.types.str;
      description = "age public recipients; the laptop keeps no identity that opens the archives it sends";
    };
    storageBox = lib.mkOption {
      default = config.myConfig.modules.state-backup-push.storageBox;
      defaultText = lib.literalExpression "config.myConfig.modules.state-backup-push.storageBox";
      description = "the Storage Box sub-account the archives go to; state-backup-push's unless set";
      type = lib.types.nullOr lib.types.attrs;
    };
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = backup;
      description = "the backup command; arguments name the sets to copy, none copies them all";
    };
    keep = lib.mkOption {
      type = lib.types.ints.positive;
      default = 4;
      description = "archives of each set kept on the Storage Box";
    };
    folders = lib.mkOption {
      type = lib.types.attrsOf (lib.types.nonEmptyListOf lib.types.str);
      default = {
        documents = [ "${homeDir}/Documents" ];
        pictures = [ "${homeDir}/Pictures" ];
        downloads = [ "${homeDir}/Downloads" ];
        north_history = map (p: "${northData}/${p}") [
          "archives"
          "fleet/.archive"
          "fleet/.hosts"
          "codex-pooled"
          "accounts-retired"
          "fram-cutovers"
          "bench"
        ];
      };
      description = "Paths per set; a set whose files are unchanged since its last copy is not sent again";
    };
    excludes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = map (p: "${northData}/${p}") [
        "codex-pooled/packages"
        "codex-pooled/cache"
        "bench/datasets"
        "bench/datasets-hosted"
        "bench/harbor-venv"
      ];
      description = "Downloaded or rebuilt parts of those paths";
    };
  };
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.storageBox != null;
        message = "home-backup-weekly has nowhere to send its archives; set storageBox here or for state-backup-push.";
      }
    ];
    home-manager.users.${username} = _: {
      systemd.user = {
        services.home-backup-weekly = {
          Unit = {
            Description = description;
            OnFailure = [ "update-notify@%N.service" ];
            X-SwitchMethod = "keep-old";
          };
          Service = {
            Slice = "agent.slice";
            Type = "oneshot";
            Nice = 15;
            CPUQuota = "400%";
            IOSchedulingClass = "idle";
            TimeoutStartSec = "8h";
            Environment = [ "PATH=/run/wrappers/bin:${lib.makeBinPath [ pkgs.coreutils ]}" ];
            ExecStart = jobRun "home-backup-weekly" "${backup}/bin/home-backup-weekly";
          };
        };
        timers.home-backup-weekly = {
          Unit.Description = description;
          Timer = {
            OnCalendar = "Sun *-*-* 06:00:00";
            Persistent = true;
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };
    };
  };
}
