{ lib, ... }: {
  noctalia.settings = {
    bar.default.start = lib.mkOrder 200 [ "daily_wallpaper" ];
    plugins.enabled = [ "nzlov/daily-wallpaper" ];
    widget.daily_wallpaper = {
      type = "nzlov/daily-wallpaper:widget";
      show_text = false;
    };
    plugin_settings."nzlov/daily-wallpaper" = {
      source = "bing";
      locale = "zh-CN";
    };
  };
}
