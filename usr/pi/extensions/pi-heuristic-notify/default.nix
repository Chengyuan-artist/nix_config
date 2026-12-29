{ config, lib, ... }:
lib.mkIf config.my.pi.enable {
  home.file.".pi/agent/extensions/pi-heuristic-notify/index.ts".source = ./index.ts;

  # Deep-merge default settings; expirySeconds = 0 keeps notifications pinned until
  # manually dismissed and stored in Noctalia's notification history.
  yq-merge.".pi/agent/pi-heuristic-notify.json" = {
    generator = builtins.toJSON;
    expr = {
      minimumRunSeconds = 10;
      minimumAwaySeconds = 5;
      urgency = "normal";
      expirySeconds = 0;
      showPrompt = true;
      notifyOnQuestion = true;
    };
  };
}
