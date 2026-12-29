{ config, lib, ... }:
let
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./index.ts
      ./transport.ts
    ];
  };
in
lib.mkIf config.my.pi.enable {
  home.file.".pi/agent/extensions/pi-noctalia-sessions".source = src;
}
