{ pkgs, lib, ... }: {
  programs.kitty = {
    enable = true;
    themeFile = "tokyo_night_night";

    font = {
      name = "MesloLGS Nerd Font";
      size = 12;
    };

    extraConfig = ''
      italic_font family="JetBrainsMono Nerd Font" style="Italic"
      bold_italic_font family="JetBrainsMono Nerd Font" style="Bold Italic"

      map ctrl+= change_font_size all +2.0
      map ctrl+shift+= change_font_size all +1.0
      map ctrl+- change_font_size all -2.0
      map ctrl+shift+- change_font_size all -1.0
      map ctrl+0 change_font_size all 0

      map --allow-fallback=shifted,ascii kitty_mod+t new_tab_with_cwd

      allow_remote_control socket-only
      listen_on unix:/tmp/kitty

      tab_bar_edge            top
      tab_bar_style           powerline
      tab_powerline_style     slanted
      tab_bar_align           left
      tab_bar_min_tabs        2
      tab_bar_margin_width    0.0
      tab_bar_margin_height   2.5 1.5
      active_tab_font_style   bold
      inactive_tab_font_style normal
      tab_activity_symbol     " ● "
      tab_title_template        "{fmt.fg.red}{bell_symbol}{activity_symbol}{fmt.fg.tab}{title[:30]}{title[30:] and '…'} [{index}]"
      active_tab_title_template "{fmt.fg.red}{bell_symbol}{activity_symbol}{fmt.fg.tab}{title[:30]}{title[30:] and '…'} [{index}]"

      # globinclude themes/noctalia.conf
    '' + lib.optionalString pkgs.stdenv.isDarwin ''

      map cmd+= change_font_size all +2.0
      map cmd+shift+= change_font_size all +1.0
      map cmd+- change_font_size all -2.0
      map cmd+shift+- change_font_size all -1.0
      map cmd+0 change_font_size all 0
      map cmd+t new_tab_with_cwd
    '';
  };

  home.packages = with pkgs;[ 
    nerd-fonts.jetbrains-mono
    nerd-fonts.meslo-lg
    noto-fonts-color-emoji
  ];
}
