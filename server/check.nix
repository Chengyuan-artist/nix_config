# nix-build --no-out-link server/check.nix
{ pkgs ? import <nixpkgs> {} }:
let
  hm = import <home-manager/modules> {
    inherit pkgs;
    configuration.imports = [ ./default.nix ];
  };
  files = hm.config.home.file;
  local = import <home-manager/modules> {
    inherit pkgs;
    configuration = {
      imports = [ ../usr/pi-web-ingress.nix ];
      home = { username = "zcy"; homeDirectory = "/home/zcy"; stateVersion = "26.05"; };
    };
  };
in pkgs.runCommand "pi-gateway-check" {
  nativeBuildInputs = [ pkgs.authelia pkgs.caddy pkgs.gnugrep ];
} ''
  export HOME="$TMPDIR"
  export AUTHELIA_SESSION_SECRET=validation-only-session-secret-000000000000000000
  export AUTHELIA_STORAGE_ENCRYPTION_KEY=validation-only-storage-key-000000000000000000
  export AUTHELIA_IDENTITY_VALIDATION_RESET_PASSWORD_JWT_SECRET=validation-only-jwt-secret-000000000000000000
  authelia validate-config --config ${files.".config/pi-gateway/authelia.yml".source}
  caddy validate --config ${files.".config/pi-gateway/Caddyfile".source} --adapter caddyfile
  for path in / /api /api/ws; do
    authelia access-control check-policy \
      --config ${files.".config/pi-gateway/authelia.yml".source} \
      --url "https://pi.mugicha.moe$path" --username zcy | grep "policy 'two_factor'"
  done
  authelia access-control check-policy \
    --config ${files.".config/pi-gateway/authelia.yml".source} \
    --url https://other.mugicha.moe | grep "policy 'deny'"
  test -f ${hm.config.home-files}/.config/systemd/user/pi-gateway-auth.service
  grep -F -- '--hostname 127.0.0.1' ${local.config.home-files}/.config/systemd/user/pi-web.service.d/ingress.conf
  touch "$out"
''
