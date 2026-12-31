{ config, lib, pkgs, ... }: {
  programs.ssh = {
    enable = true;
    # Private per-user hosts (e.g. intranet servers, per-host User overrides for
    # `Host tso.<name>`). Placed before generated Host blocks by Home Manager so
    # private overrides take precedence; ignored silently by OpenSSH if absent.
    includes = [ "~/Gist/Config/ssh.conf" ];
    enableDefaultConfig = false;

    settings = {
      "*" = {
        ForwardAgent = false;
        AddKeysToAgent = "no";
        Compression = false;
        ServerAliveInterval = 0;
        ServerAliveCountMax = 3;
        HashKnownHosts = false;
        UserKnownHostsFile = "~/.ssh/known_hosts";
        ControlMaster = "no";
        ControlPath = "~/.ssh/master-%r@%n:%p";
        ControlPersist = "no";
      };
      # https://docs.github.com/zh/authentication/troubleshooting-ssh/using-ssh-over-the-https-port
      "github.com" = {
        HostName = "ssh.github.com";
        Port = 443;
        User = "git";
        ProxyCommand = "${pkgs.netcat}/bin/nc -X connect -x 127.0.0.1:${toString config.proxyPort} %h %p";
      };
    };
  };
}
