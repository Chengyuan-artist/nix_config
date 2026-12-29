{ config, lib, ... }:
let
  outputs = config.noctalia.lockscreenOutputs;

  # Reference canvas used by Noctalia to rescale coordinates across monitor resolutions.
  refWidth = 2560.0;
  refHeight = 1440.0;

  loginBoxId = output: "lockscreen-login-box@${output}";
  clockId = output: "lockscreen-clock@${output}";

  mkLoginBox = output: {
    name = loginBoxId output;
    value = {
      type = "login_box";
      inherit output;
      box_width = 400.0;
      box_height = 70.0;
      cx = refWidth / 2.0;
      cy = 1184.0;
      placement_width = refWidth;
      placement_height = refHeight;
      rotation = 0.0;
      settings = {
        background_color = "surface_container";
        background_opacity = 0.75;
        background_radius = 12.0;
        center_password_text = false;
        input_opacity = 0.75;
        input_radius = 6.0;
        layout = "compact";
        show_caps_lock = true;
        show_keyboard_layout = true;
        show_login_button = true;
        show_media = true;
        show_media_controls = true;
        show_password_reveal = true;
        show_session_buttons = false;
        show_unlock_hint = true;
        show_weather = true;
      };
    };
  };

  mkClock = output: {
    name = clockId output;
    value = {
      type = "clock";
      inherit output;
      box_width = 656.0;
      box_height = 240.0;
      cx = refWidth / 2.0;
      cy = 288.0;
      placement_width = refWidth;
      placement_height = refHeight;
      rotation = 0.0;
      settings = {
        background = false;
        background_color = "surface";
        color = "surface";
        shadow = true;
      };
    };
  };
in
{
  noctalia.settings.lockscreen_widgets = {
    enabled = true;
    schema_version = 2;
    widget_order = (map loginBoxId outputs) ++ (map clockId outputs);
    grid = {
      cell_size = 16;
      major_interval = 4;
      visible = true;
    };
    widget = builtins.listToAttrs ((map mkLoginBox outputs) ++ (map mkClock outputs));
  };
}
