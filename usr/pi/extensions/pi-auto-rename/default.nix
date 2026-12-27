{ config, lib, ... }:
let
  sources = import ../../../../npins { input = ./sources.json; };
in
lib.mkIf config.my.pi.enable {
  home.file.".pi/agent/extensions/pi-auto-rename".source = sources.pi-auto-rename.outPath;

  yq-merge.".pi/agent/auto-rename.json" = {
    generator = builtins.toJSON;
    expr = {
      enabled = true;
      model = "deepseek-jw/deepseek-flash";
      firstAfterMin = 5;
      repeatEveryMin = 3;
      maxCoreWidth = 24;
      debug = false;
      lang = "auto";
    };
  };
}
