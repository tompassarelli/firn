{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.myConfig.modules.framework;
  username = config.myConfig.modules.users.username;
  sleepDrain = pkgs.writeShellApplication {
    name = "sleep-drain";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.util-linux
      pkgs.systemd
    ];
    runtimeEnv.DRAIN_USER = username;
    text = builtins.readFile ./sleep-drain.sh;
  };
in
{
  options.myConfig.modules.framework.enable = lib.mkEnableOption "Framework Computer specific tools";
  config = lib.mkIf cfg.enable {
    boot.extraModprobeConfig = ''
      options mt7925_common disable_clc=1
      options mt7925e disable_aspm=1

    '';
    services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="drm", KERNEL=="card[0-9]*", DRIVERS=="amdgpu", ATTR{device/power_dpm_force_performance_level}="high"
    '';
    systemd.services.nvme-link-substates-off = {
      description = "Turn off PCIe ASPM L1.1 and L1.2 on the WD NVMe drive's link";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        for dev in /sys/bus/pci/devices/*; do
          [ "$(cat "$dev/vendor")" = 0x15b7 ] && [ "$(cat "$dev/class")" = 0x010802 ] || continue
          echo 0 > "$dev/link/l1_2_aspm"
          echo 0 > "$dev/link/l1_1_aspm"
        done
      '';
    };
    networking.networkmanager.dispatcherScripts =
      map
        (type: {
          inherit type;
          source = "${sleepDrain}/bin/sleep-drain";
        })
        [
          "pre-down"
          "basic"
        ];
    services.logind.settings.Login = {
      HandleLidSwitch = "suspend";
      HandleLidSwitchExternalPower = "ignore";
    };
  };
}
