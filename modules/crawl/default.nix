{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.myConfig.modules.crawl;
in
{
  options.myConfig.modules.crawl.enable = lib.mkEnableOption "Dungeon Crawl Stone Soup, tiles build";
  config = lib.mkIf cfg.enable { environment.systemPackages = [ pkgs.crawlTiles ]; };
}
