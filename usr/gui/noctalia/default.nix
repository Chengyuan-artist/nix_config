{ config, lib, pkgs, ... }:
let
  tomlFormat = pkgs.formats.toml { };
in
{
  imports = [
    ./settings.nix
    ./lockscreen.nix
    ./plugins
  ];

  options.noctalia = {
    settings = lib.mkOption {
      type = tomlFormat.type;
      default = { };
      description = "Declarative Noctalia configuration written to ~/.config/noctalia/config.toml.";
    };

    lockscreenOutputs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "eDP-1"
        "DP-1"
        "DP-2"
        "HDMI-A-1"
      ];
      description = "Monitor connector names that receive the shared lockscreen widget layout template.";
    };
  };

  config = {
    xdg.configFile."noctalia/config.toml".source =
      tomlFormat.generate "noctalia-config.toml" config.noctalia.settings;
  };
}
