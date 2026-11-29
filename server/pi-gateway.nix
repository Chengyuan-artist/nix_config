{ config, pkgs, ... }:
let
  home = config.home.homeDirectory;
  private = "${home}/.config/pi-gateway/private";
  state = "${home}/.local/share/pi-gateway";
  yaml = pkgs.formats.yaml {};
  autheliaConfig = yaml.generate "authelia.yml" {
    server.address = "tcp://127.0.0.1:9091/";
    authentication_backend.file = {
      path = "${private}/users.yml";
      password.algorithm = "argon2";
    };
    access_control = {
      default_policy = "deny";
      rules = [{ domain = "pi.mugicha.moe"; policy = "two_factor"; }];
    };
    session.cookies = [{
      domain = "mugicha.moe";
      authelia_url = "https://auth.mugicha.moe";
      default_redirection_url = "https://pi.mugicha.moe";
    }];
    storage.local.path = "${state}/db.sqlite3";
    notifier.filesystem.filename = "${state}/notifications.txt";
    totp.issuer = "mugicha.moe";
    regulation = { max_retries = 5; find_time = "2m"; ban_time = "5m"; };
  };
  caddyfile = pkgs.writeText "pi-gateway-Caddyfile" ''
    {
      admin 127.0.0.1:2020
    }
    auth.mugicha.moe {
      reverse_proxy 127.0.0.1:9091
    }
    pi.mugicha.moe {
      route {
        forward_auth 127.0.0.1:9091 {
          uri /api/authz/forward-auth
          copy_headers Remote-User Remote-Groups Remote-Email Remote-Name
        }
        reverse_proxy 127.0.0.1:13041 {
          flush_interval -1
        }
      }
    }
  '';
in {
  home.packages = [ pkgs.authelia pkgs.caddy ];
  home.file = {
    ".config/pi-gateway/authelia.yml".source = autheliaConfig;
    ".config/pi-gateway/Caddyfile".source = caddyfile;
    # Home Manager cannot grant a user unit CAP_NET_BIND_SERVICE.
    ".config/pi-gateway/pi-gateway-caddy.service".text = ''
      [Unit]
      Description=Pi gateway HTTPS and two-factor authentication
      After=network-online.target
      Wants=network-online.target

      [Service]
      User=${config.home.username}
      Environment=HOME=${home}
      Environment=XDG_DATA_HOME=${home}/.local/share
      ExecStart=${home}/.nix-profile/bin/caddy run --config ${home}/.config/pi-gateway/Caddyfile --adapter caddyfile
      ExecReload=${home}/.nix-profile/bin/caddy reload --config ${home}/.config/pi-gateway/Caddyfile --adapter caddyfile
      AmbientCapabilities=CAP_NET_BIND_SERVICE
      CapabilityBoundingSet=CAP_NET_BIND_SERVICE
      NoNewPrivileges=true
      PrivateTmp=true
      ProtectSystem=full
      UMask=0077
      Restart=on-failure
      RestartSec=5

      [Install]
      WantedBy=multi-user.target
    '';
  };
  systemd.user.services = {
    pi-gateway-upstream = {
      Unit = {
        Description = "Pi Web via Tailscale HTTP CONNECT";
        After = [ "tailscaled-official.service" ];
        Requires = [ "tailscaled-official.service" ];
      };
      Service = {
        ExecStart = "${pkgs.socat}/bin/socat TCP4-LISTEN:13041,bind=127.0.0.1,reuseaddr,fork PROXY:127.0.0.1:100.81.162.24:30141,proxyport=${toString config.my.tailscale.instances.official.httpPort}";
        Restart = "on-failure";
        RestartSec = 5;
      };
      Install.WantedBy = [ "default.target" ];
    };
    pi-gateway-auth = {
      Unit.Description = "Authelia for pi.mugicha.moe";
      Service = {
        ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p ${state}";
        ExecStart = "${pkgs.authelia}/bin/authelia --config ${autheliaConfig}";
        EnvironmentFile = "${private}/secrets.env";
        WorkingDirectory = home;
        UMask = "0077";
        Restart = "on-failure";
        RestartSec = 5;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
