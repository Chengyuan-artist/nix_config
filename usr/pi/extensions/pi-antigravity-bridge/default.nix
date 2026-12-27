{ config, pkgs, lib, ... }:
let
  cfg = config.my.pi;
  sources = import ../../../../npins { input = ./sources.json; };
  pkgName = "pi-" + "antigravity" + "-bridge";
  pkg = pkgs.buildNpmPackage {
    name = pkgName;
    src = sources.estebanforge-pi-extensions.outPath + "/packages/${pkgName}";
    patches = [
      ./ephemeral-route.patch
      ./discovery-timeout.patch
      ./schedule-wait.patch
    ];
    # Pi injects @earendil-works/* at runtime; sibling workspace packages
    # (@estebanforge/pi-ask-shared, pi-tui-dialogs) have zero external deps
    # and are copied directly into node_modules in postInstall.
    postPatch = ''
      ${lib.getExe pkgs.jq} '
        del(.devDependencies, .peerDependencies, .peerDependenciesMeta, .scripts)
        | del(.dependencies["@estebanforge/pi-ask-shared"], .dependencies["@estebanforge/pi-tui-dialogs"])
      ' package.json > package.json.tmp
      mv package.json.tmp package.json
      cp ${./package-lock.json} package-lock.json
    '';
    npmDepsHash = "sha256-9Rx9Z5p9TTCMEjXrO9znPenSQq9H8PPlG0Zrm7DrriA=";
    dontNpmBuild = true;
    npmRebuildFlags = [ "--ignore-scripts" ];
    postInstall = ''
      dir="$out/lib/node_modules/@estebanforge/${pkgName}"
      mkdir -p "$dir/node_modules/@estebanforge"
      cp -r ${sources.estebanforge-pi-extensions}/packages/pi-ask-shared "$dir/node_modules/@estebanforge/pi-ask-shared"
      cp -r ${sources.estebanforge-pi-extensions}/packages/pi-tui-dialogs "$dir/node_modules/@estebanforge/pi-tui-dialogs"
      # Hoist root entrypoint so Pi's banner shows the package name instead of "extensions",
      # while keeping ./extensions/index.ts intact for pi-hermes-memory's child-session wrapper.
      ${lib.getExe pkgs.jq} '.pi.extensions = ["./index.ts"]' "$dir/package.json" > "$dir/package.json.tmp"
      mv "$dir/package.json.tmp" "$dir/package.json"
      echo 'export { default } from "./extensions/index.ts";' > "$dir/index.ts"
    '';
  };
  extRoot = "${pkg}/lib/node_modules/@estebanforge/${pkgName}";
in
{
  options.my.pi.antigravityBridgeDir = lib.mkOption {
    type = lib.types.str;
    readOnly = true;
    description = "Store directory of the packaged @estebanforge bridge extension.";
  };

  config = {
    my.pi.antigravityBridgeDir = extRoot;

    home.file = lib.mkIf cfg.enable {
      ".pi/agent/extensions/${pkgName}".source = extRoot;
      ".pi/extensions-data/estebanforge/${pkgName}/direct-tools.txt".source = ./direct-tools.txt;
      ".pi/extensions-data/estebanforge/${pkgName}/prompt-append.md".source = ./prompt-append.md;
    };
  };
}
