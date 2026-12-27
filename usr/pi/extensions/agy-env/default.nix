{ config, lib, ... }:
lib.mkIf config.my.pi.enable {
  home.file.".pi/agent/extensions/agy-env/index.ts".source = ./index.ts;
}
