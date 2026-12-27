{ config, pkgs, lib, ... }:
let
  sources = import ../../../../npins { input = ./sources.json; };
  pkg = pkgs.applyPatches {
    name = "pi-co-authored-by";
    src = sources.shelken-pi-extensions.outPath + "/extensions/pi-co-authored-by";
    patches = [ ./python-heredoc.patch ];
    # Hoist entrypoint to root so Pi's compact banner displays "pi-co-authored-by" instead of "src".
    postPatch = ''
      ${lib.getExe pkgs.jq} '.pi.extensions = ["./index.ts"]' package.json > package.json.tmp
      mv package.json.tmp package.json
      echo 'export { default } from "./src/index.ts";' > index.ts
    '';
  };
in
lib.mkIf config.my.pi.enable {
  home.file.".pi/agent/extensions/pi-co-authored-by".source = pkg;
}
