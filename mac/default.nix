{ pkgs, ... }: {
  imports = [
    ../usr/basic.nix
    ../usr/nvim-ext
    ../usr/yazi.nix
    ../usr/fzf.nix
    ../usr/npins
    ../usr/gui/kitty.nix
    ../usr/gui/rex.nix
  ];

  home.packages = [
    pkgs.wget
    pkgs.curl
    pkgs.typst
    pkgs.pandoc
    pkgs.yq-go
    pkgs.cachix
    pkgs.btop
  ];

  home.sessionVariables = {
    LANG = "zh_CN.UTF-8";
  };
}
