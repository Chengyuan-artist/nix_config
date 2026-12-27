{ lib, ... }: {
  imports = [
    ./cachix-push.nix
    ./syncthing-gist-ignore.nix
    ./yq-merge.nix
  ];
  options = {
    proxyPort = lib.mkOption {
      type = lib.types.number;
      default = 7890;
      description = ''
        代理端口号
      '';
    };
  };
}
