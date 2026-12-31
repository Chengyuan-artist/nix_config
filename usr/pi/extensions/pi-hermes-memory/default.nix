{ config, pkgs, lib, ... }:
let
  cfg = config.my.pi;
  sources = import ../../../../npins { input = ./sources.json; };
  bridgeEntry = "${cfg.antigravityBridgeDir}/extensions/index.ts";
  pkg = pkgs.buildNpmPackage {
    name = "pi-hermes-memory";
    src = sources.pi-hermes-memory;
    # Pi supplies @earendil-works/* at runtime.
    postPatch = ''
      ${lib.getExe pkgs.jq} 'del(.devDependencies, .peerDependencies, .scripts)' package.json > package.json.tmp
      mv package.json.tmp package.json
      cp ${./package-lock.json} package-lock.json
    '';
    npmDepsHash = "sha256-1tpl//43LmlNOr6/0bXAnHdCeXWer+3UK+aOs6/iIxA=";
    dontNpmBuild = true;
    # Use our hermes-review wrapper as the root entrypoint so:
    # 1. Pi's banner displays "pi-hermes-memory" instead of "src";
    # 2. Antigravity review runs in an isolated child session with the Nix-managed bridge;
    # 3. No separate `local/hermes-review` package or systemd path watcher is needed.
    postInstall = ''
      dir="$out/lib/node_modules/pi-hermes-memory"
      ${lib.getExe pkgs.jq} '.pi.extensions = ["./index.js"]' "$dir/package.json" > "$dir/package.json.tmp"
      mv "$dir/package.json.tmp" "$dir/package.json"
      substitute ${./hermes-review-wrapper.js} "$dir/index.js" \
        --replace-fail '@BRIDGE_ENTRY@' ${lib.escapeShellArg bridgeEntry} \
        --replace-fail '@ENV_BIN@' ${lib.escapeShellArg "${pkgs.coreutils}/bin/env"} \
        --replace-fail '@NODE_BIN@' ${lib.escapeShellArg "${pkgs.nodejs}/bin/node"}
    '';
  };
in
lib.mkIf cfg.enable {
  home.file.".pi/agent/extensions/pi-hermes-memory".source = "${pkg}/lib/node_modules/pi-hermes-memory";
}
