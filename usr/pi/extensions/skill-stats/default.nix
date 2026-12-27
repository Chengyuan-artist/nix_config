{ config, lib, ... }:
lib.mkIf config.my.pi.enable {
  home.file.".pi/agent/extensions/skill-stats/index.ts".source = ./index.ts;
}
