{ lib, ... }: {
  noctalia.settings = {
    bar = {
      order = [ "default" ];
      default = {
        enabled = true;
        position = "top";
        margin_ends = 0;
        padding = 8;
        widget_spacing = 4;
        background_opacity = 1.0;
        start = lib.mkMerge [
          (lib.mkOrder 100 [ "launcher" ])
          (lib.mkOrder 500 [ "taskbar" ])
        ];
        center = [
          "media"
          "clock"
          "weather"
        ];
        end = [
          "tray"
          "clipboard"
          "cpu"
          "ram"
          "notifications"
          "battery"
          "control-center"
        ];
      };
    };

    widget.taskbar = {
      group_by_workspace = true;
      hide_empty_workspaces = true;
      show_workspace_label = false;
      workspace_group_inactive_border_color = "surface";
    };

    dock = {
      enabled = false;
    };

    idle = {
      behavior_order = [
        "lock"
        "screen-off"
        "lock-and-suspend"
      ];
      behavior = {
        lock = {
          enabled = true;
          timeout = 600.0;
          action = "lock";
        };
        screen-off = {
          enabled = true;
          timeout = 660.0;
          locked_timeout = 60.0;
          action = "screen_off";
        };
        lock-and-suspend = {
          enabled = false;
          timeout = 900.0;
          action = "lock_and_suspend";
        };
      };
    };

    lockscreen = {
      enabled = true;
      blurred_desktop = true;
      blur_intensity = 0.8;
      transition_duration = 0.0;
    };

    osd.kinds = {
      power_profile = true;
      keyboard_layout = false;
    };

    shell = {
      launch_apps_custom_command = "env LANG=zh_CN.UTF-8 $CMD";
      setup_wizard_enabled = false;
      launch_apps_as_systemd_services = true;
      animation = {
        enabled = true;
      };
      screenshot = {
        directory = "~/Pictures/Screenshots";
        save_to_file = true;
        copy_to_clipboard = true;
      };
    };

    theme = {
      mode = "light";
      templates = {
        enable_builtin_templates = true;
        builtin_ids = [ "niri" ];
        enable_community_templates = true;
        community_ids = [ "fcitx5" ];
      };
    };
  };
}
