{ config, lib, pkgs, ... }:
lib.mkIf (config.my.pi.enable && pkgs.stdenv.isLinux) {
  home.file.".pi/agent/extensions/pi-heuristic-notify/index.ts".source = ./index.ts;

  # Deep-merge default settings; expirySeconds = null omits --expire-time so Noctalia
  # uses its standard notification timeout (auto-dismissing toasts consistently with
  # other notifications while keeping them in notification history).
  yq-merge.".pi/agent/pi-heuristic-notify.json" = {
    generator = builtins.toJSON;
    expr = {
      minimumRunSeconds = 10;
      minimumAwaySeconds = 5;
      urgency = "normal";
      expirySeconds = null;
      showPrompt = true;
      notifyOnQuestion = true;
    };
  };
}
