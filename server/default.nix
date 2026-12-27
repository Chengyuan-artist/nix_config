{ ... }: {
  imports = [
    ../usr/basic.nix
    ./pi-gateway.nix
  ];

  # Server only hosts the Authelia/Caddy gateway, not Pi CLI or desktop sync.
  my.pi.enable = false;
}
