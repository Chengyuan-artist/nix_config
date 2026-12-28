{ config, pkgs, lib, ... }:
let
  sources = import ../../../../npins { input = ./sources.json; };
  pkg = pkgs.applyPatches {
    name = "pi-auto-rename";
    src = sources.pi-auto-rename.outPath;
    patches = [ ./clean-skill-and-title-length.patch ];
  };
in
lib.mkIf config.my.pi.enable {
  home.file.".pi/agent/extensions/pi-auto-rename".source = pkg;

  yq-merge.".pi/agent/auto-rename.json" = {
    generator = builtins.toJSON;
    expr = {
      enabled = true;
      model = "deepseek-jw/deepseek-flash";
      firstAfterMin = 5;
      repeatEveryMin = 3;
      maxCoreWidth = 64;
      debug = false;
      lang = "auto";
    };
  };
}
