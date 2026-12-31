{ config, pkgs, lib, ... }: let
  mihomo-tui = pkgs.callPackage ./package.nix {};

  clashBasePath = "${config.home.homeDirectory}/Gist/mihomo/base.json";
  hasClashBase = builtins.pathExists clashBasePath;
  clashBase = builtins.fromJSON (builtins.readFile clashBasePath);

  # Upstream mihomo-tui resolves its config via Rust's directories::ProjectDirs
  # ("io.github", "potoo0", "mihomo-tui"), which uses ~/Library/Application Support
  # on macOS and $XDG_CONFIG_HOME on Linux.
  configTarget =
    if pkgs.stdenv.isDarwin
    then "Library/Application Support/io.github.potoo0.mihomo-tui/config.yaml"
    else ".config/mihomo-tui/config.yaml";

  yaml = pkgs.formats.yaml {};
in {
  cachix_packages = [ mihomo-tui ];

  home.packages = [
    pkgs.mihomo
    mihomo-tui
  ] ++ lib.optionals pkgs.stdenv.isLinux [
    (pkgs.makeDesktopItem {
      name = "mihomo-tui";
      desktopName = "Mihomo TUI";
      keywords = ["mihomo" "clash" "tui"];
      exec = "kitty mihomo-tui";
      icon = pkgs.mihomo.src + /Meta.png;
    })
  ];

  home.file.${configTarget} = lib.mkIf hasClashBase {
    source = yaml.generate "mihomo-tui-config.yaml" {
      mihomo-api = "http://${clashBase.external-controller}";
      mihomo-secret = clashBase.secret;
      log-file = "/tmp/mihomo-tui.log";
    };
  };
}
