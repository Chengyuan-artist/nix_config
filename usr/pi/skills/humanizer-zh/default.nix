{ config, pkgs, lib, ... }:
let
  sources = import ../../../../npins { input = ./sources.json; };
  pkg = pkgs.applyPatches {
    name = "humanizer-zh";
    src = sources.humanizer-zh.outPath;
    # Mark skill as manual-invocation only (/skill:humanizer-zh).
    postPatch = ''
      awk 'NR==1 && /^---$/ { print; print "disable-model-invocation: true"; next } { print }' SKILL.md > SKILL.md.tmp
      mv SKILL.md.tmp SKILL.md
    '';
  };
in
lib.mkIf config.my.pi.enable {
  home.file.".pi/agent/skills/humanizer-zh".source = pkg;
}
