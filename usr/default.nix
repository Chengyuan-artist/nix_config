{ pkgs, ... }: {
  imports = [
    ./basic.nix
    ./nvim-ext
    ./yazi.nix
    ./pages-ci.nix
    ./pi-web-ingress.nix
    ./fzf.nix
    ./npins
    ./gui
  ];
  home.packages = [
    pkgs.wl-clipboard
    pkgs.wget
    pkgs.curl
    pkgs.typst
    pkgs.pandoc
    pkgs.drawio
    pkgs.xvfb-run
    pkgs.yq-go
    pkgs.cachix
    pkgs.btop
  ];

  # https://home-manager.dev/manual/26.05/index.xhtml#sec-usage-gpu-sudo
  # Make nixpkgs programs able to use gpu. This method need sudo.
  # Method without sudo is NixGL, but it may have some issues when nix programs lanching native programs.
  targets.genericLinux.enable = true;

  home.sessionVariables = {
    LANG = "zh_CN.UTF-8";
  };

  # 禁用 makepkg 默认生成 -debug 包
  home.file.".makepkg.conf".text = ''
    OPTIONS+=(!debug)
  '';

  # 中日韩字体优先级：简体中文 > 繁体中文 > 日文
  fonts.fontconfig.defaultFonts = {
    sansSerif = [ "Noto Sans CJK SC" "Noto Sans CJK TC" "Noto Sans CJK JP" ];
    serif = [ "Noto Serif CJK SC" "Noto Serif CJK TC" "Noto Serif CJK JP" ];
    monospace = [ "Noto Sans Mono CJK SC" "Noto Sans Mono CJK TC" "Noto Sans Mono CJK JP" ];
  };
}
