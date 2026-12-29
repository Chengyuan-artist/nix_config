{ lib, ... }:
let
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./plugin.toml
      ./service.luau
      ./widget.luau
      ./panel.luau
    ];
  };
in
{
  home.file.".local/share/noctalia/plugins/pi-sessions".source = src;

  noctalia.settings = {
    bar.default.start = lib.mkAfter [ "pi_sessions" ];
    plugins.enabled = [ "local/pi-sessions" ];
    widget.pi_sessions = {
      type = "local/pi-sessions:widget";
    };
  };
}
