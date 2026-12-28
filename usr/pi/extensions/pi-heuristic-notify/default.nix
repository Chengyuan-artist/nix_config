{ config, lib, ... }:
lib.mkIf config.my.pi.enable {
  home.file.".pi/agent/extensions/pi-heuristic-notify/index.ts".source = ./index.ts;

  # Deep-merge default settings; expirySeconds = 0 keeps notifications pinned in DMS
  # until manually dismissed.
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
