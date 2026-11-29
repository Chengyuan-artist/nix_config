{ pkgs, ... }: {
  # Keep the existing pi-web service/password; override only its bind address.
  home.file.".config/systemd/user/pi-web.service.d/ingress.conf".text = ''
    [Service]
    ExecStart=
    ExecStart=/usr/bin/pi-web --hostname 127.0.0.1 --port 30141 --no-open
  '';
  systemd.user.services.pi-web-tailnet = {
    Unit = {
      Description = "Expose loopback Pi Web to the tailnet";
      After = [ "tailscaled-official.service" "pi-web.service" ];
      Requires = [ "tailscaled-official.service" ];
    };
    Service = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.tailscale}/bin/tailscale --socket /tmp/tailscale-official.sock serve --bg --tcp=30141 tcp://127.0.0.1:30141";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };
}
