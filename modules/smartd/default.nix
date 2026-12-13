{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.myConfig.modules.smartd;
  username = config.myConfig.modules.users.username;
  desktopAlert = pkgs.writeShellScript "smartd-desktop-alert" ''
    set -u
    ${pkgs.coreutils}/bin/cat >/dev/null
    uid=$(${pkgs.coreutils}/bin/id -u ${lib.escapeShellArg username} 2>/dev/null) || exit 0
    bus="/run/user/$uid/bus"
    [ -S "$bus" ] || exit 0
    summary="Disk health alert: ''${SMARTD_DEVICESTRING:-unknown}"
    body="''${SMARTD_MESSAGE:-SMART warning}"
    ${pkgs.util-linux}/bin/runuser -u ${lib.escapeShellArg username} -- \
      ${pkgs.coreutils}/bin/env "DBUS_SESSION_BUS_ADDRESS=unix:path=$bus" \
      ${pkgs.libnotify}/bin/notify-send -u critical "$summary" "$body" || true
  '';
in
{
  options.myConfig.modules.smartd.enable =
    lib.mkEnableOption "smartd NVMe and disk SMART health monitoring with desktop alerts";
  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ pkgs.smartmontools ];
    services.smartd = {
      enable = true;
      autodetect = true;
      defaults.autodetected = "-a -W 4,65,75 -s (S/../.././03|L/../../7/04)";
      notifications = {
        wall.enable = true;
        x11.enable = false;
        mail = {
          enable = true;
          recipient = username;
          mailer = "${desktopAlert}";
        };
      };
    };
  };
}
