{ config, pkgs, lib, ... }:
let
  sources = import ../../../../npins { input = ./sources.json; };
  pkg = pkgs.applyPatches {
    name = "pi-learn";
    src = sources.pi-learn.outPath;
    # Hoist entrypoint to root so Pi's compact banner displays "pi-learn" instead of "src".
    postPatch = ''
      ${lib.getExe pkgs.jq} '.pi.extensions = ["./index.ts"]' package.json > package.json.tmp
      mv package.json.tmp package.json
      echo 'export { default } from "./src/index.ts";' > index.ts
    '';
  };
in
lib.mkIf config.my.pi.enable {
  home.file.".pi/agent/extensions/pi-learn".source = pkg;
}
