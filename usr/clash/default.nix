{ config, pkgs, lib, ... }:

let
  proxyPort = toString config.proxyPort;
  proxyUrl = "http://127.0.0.1:${proxyPort}";
in
{  
  imports = [
    ./tui
  ];

  home.packages = [
    pkgs.mihomo
    pkgs.yq-go
  ];

  systemd.user.services.clash = {
    Unit = {
      Description = "Auto start clash";
      After = ["network.target"];
    };
    Install = {
      WantedBy = ["default.target"];
    };
    Service = {
      ExecStart = "${pkgs.mihomo}/bin/mihomo -d %h/Gist/mihomo";
    };
  };

  launchd.agents.clash = {
    enable = true;
    config = {
      ProgramArguments = [
        "${pkgs.mihomo}/bin/mihomo"
        "-d"
        "${config.home.homeDirectory}/Gist/mihomo"
      ];
      RunAtLoad = true;
      KeepAlive = {
        Crashed = true;
        SuccessfulExit = false;
      };
      ProcessType = "Background";
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/mihomo.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/mihomo.err.log";
    };
  };

  # macOS GUI 应用不读取 ~/.zshenv：
  # 1. launchctl setenv 注入用户会话环境变量，供 Electron/IDE 等读取环境变量的应用使用
  # 2. networksetup 配置系统代理，供 Chrome/Safari 等只读系统代理、忽略环境变量的应用使用
  launchd.agents.clash-proxy-env = {
    enable = true;
    config = {
      ProgramArguments = [
        "/bin/sh"
        "-c"
        ''
          for var in HTTP_PROXY HTTPS_PROXY FTP_PROXY http_proxy https_proxy ftp_proxy; do
            /bin/launchctl setenv "$var" "${proxyUrl}"
          done

          # 仅对已启用的物理网卡服务 (Device: en*) 设置系统代理，跳过 Tailscale 等虚拟接口
          /usr/sbin/networksetup -listnetworkserviceorder | /usr/bin/awk '
            /^\([0-9]+\) / {
              svc = $0
              sub(/^\([0-9]+\) /, "", svc)
              next
            }
            /^\(Hardware Port: .*, Device: en[0-9]+\)$/ {
              if (svc != "") print svc
              svc = ""
              next
            }
            { svc = "" }
          ' | while IFS= read -r svc; do
            /usr/sbin/networksetup -setwebproxy "$svc" 127.0.0.1 "${proxyPort}"
            /usr/sbin/networksetup -setsecurewebproxy "$svc" 127.0.0.1 "${proxyPort}"
            /usr/sbin/networksetup -setproxybypassdomains "$svc" \
              127.0.0.1 localhost "*.local" 192.168.0.0/16 10.0.0.0/8 172.16.0.0/12 "<local>"
          done
        ''
      ];
      RunAtLoad = true;
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/clash-proxy-env.err.log";
    };
  };

  my.syncthing.Gist-stignore = [
    "/mihomo/cache.db*"
  ];

  programs.zsh.envExtra = lib.mkBefore ''
    # proxy
    ## default
    HTTP_PROXY="${proxyUrl}"
    export HTTPS_PROXY="$HTTP_PROXY"
    export HTTP_PROXY="$HTTP_PROXY"
    export FTP_PROXY="$HTTP_PROXY"
    export http_proxy="$HTTP_PROXY"
    export https_proxy="$HTTP_PROXY"
    export ftp_proxy="$HTTP_PROXY"
  '';

  programs.zsh.initContent = lib.mkBefore ''
    unset_proxy() {
      unset HTTPS_PROXY
      unset HTTP_PROXY
      unset FTP_PROXY
      unset https_proxy
      unset http_proxy
      unset ftp_proxy
      unset HTTPS_PORT
      unset HTTP_PORT
      unset FTP_PORT
      unset https_port
      unset http_port
      unset ftp_port
      unset ALL_PROXY
      unset all_proxy
      unset NO_PROXY
      unset no_proxy
      unset RSYNC_PROXY
      unset rsync_proxy
    }
  '';

}
