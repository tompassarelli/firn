{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.myConfig.modules.via;
in
{
  options.myConfig.modules.via.enable =
    lib.mkEnableOption "VIA and Keychron Launcher keyboard configurator access";
  config = lib.mkIf cfg.enable {
    services.udev.packages = [
      (pkgs.writeTextDir "lib/udev/rules.d/70-via.rules" ''
        KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{idVendor}=="3434", MODE="0660", TAG+="uaccess"
        SUBSYSTEMS=="usb", ATTRS{idVendor}=="c2ab", ATTRS{idProduct}=="3939", TAG+="uaccess"
      '')
    ];
  };
}
