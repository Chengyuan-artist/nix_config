{ config, pkgs, lib, ... }:
let
  lazygitSrc = (import ../../npins { input = ./sources.json; }).lazygit;
  patchedLazygit = pkgs.lazygit.overrideAttrs (old: {
    version = lib.removePrefix "v" lazygitSrc.version;
    src = lazygitSrc.outPath;
    patches = (old.patches or [ ]) ++ [ ./co-author.patch ];
    nativeCheckInputs = (old.nativeCheckInputs or [ ]) ++ [ pkgs.git ];
    postCheck = (old.postCheck or "") + "\n" + ''
      go test ./pkg/commands/git_commands ./pkg/commands/models ./pkg/config ./pkg/gui/presentation ./pkg/gui/presentation/authors
    '';
  });
in
{
  cachix_packages = [ config.programs.lazygit.package ];

  programs.lazygit = {
    enable = true;
    package = patchedLazygit;
    settings = {
      gui = {
        commitAuthorLongLength = 6;
        commitCoAuthorLongLength = 4;
      };
    };
  };
}
