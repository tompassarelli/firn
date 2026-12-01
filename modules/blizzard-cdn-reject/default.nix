{
  config,
  lib,
  ...
}:
let
  cfg = config.myConfig.modules.blizzard-cdn-reject;
  rule = "OUTPUT -d 137.221.64.0/24 -p tcp -j REJECT --reject-with tcp-reset";
in
{
  options.myConfig.modules.blizzard-cdn-reject.enable =
    lib.mkEnableOption "an immediate TCP reset for Blizzard's US CDN range (us.cdn.blizzard.com), unreachable from this network, so Battle.net games fail over to level3 instead of waiting out SYN timeouts at launch";
  config = lib.mkIf cfg.enable {
    networking.firewall = {
      extraCommands = ''
        iptables -D ${rule} 2>/dev/null || true
        iptables -I ${rule}
      '';
      extraStopCommands = ''
        iptables -D ${rule} 2>/dev/null || true
      '';
    };
  };
}
