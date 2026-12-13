{ config, lib, ... }:
let
  cfg = config.myConfig.modules.boot;
in
{
  options.myConfig.modules.boot.enable = lib.mkEnableOption "boot configuration";
  config = lib.mkIf cfg.enable {
    boot = {
      kernel.sysctl = {
        "kernel.hardlockup_panic" = 1;
        "kernel.panic" = 20;
        "kernel.panic_on_oops" = 1;
        "kernel.softlockup_all_cpu_backtrace" = 1;
        "kernel.softlockup_panic" = 0;
      };
      kernelModules = [ "uinput" ];
      kernelParams = [
        "amdgpu.gpu_recovery=1"
        "nmi_watchdog=panic"
        "amdgpu.cwsr_enable=0"
        "amdgpu.dcdebugmask=0x10"
        "nvme_core.default_ps_max_latency_us=0"
      ];
      loader = {
        efi.canTouchEfiVariables = true;
        systemd-boot.enable = true;
        systemd-boot.memtest86.enable = true;
      };
    };
  };
}
