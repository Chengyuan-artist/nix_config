{ config, lib, ... }:
lib.mkIf config.my.pi.enable {
  home.file.".pi/agent/extensions/response-time/index.ts".source = ./index.ts;
}
