{ config, pkgs, lib, ... }:
let
  cfg = config.my.pi;
  sources = import ../../../../npins { input = ./sources.json; };
  pkgName = "pi-antigravity-bridge";

  # Wrapper around the host-installed official `agy` binary (e.g. ~/.local/bin/agy).
  # Filename stays `agy` (required by T3 Code); the script skips itself via
  # `readlink -f "$0"` and resolves the real binary from PATH / ~/.local/bin.
  agyWrapper = pkgs.writeShellApplication {
    name = "agy";
    runtimeInputs = [ pkgs.coreutils pkgs.gnugrep ];
    text = builtins.readFile ./agy-wrapper.sh;
  };
  agyBinPath = "${agyWrapper}/bin/agy";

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
  options.my.pi = {
    antigravityBridgeDir = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      description = "Store directory of the packaged @estebanforge bridge extension.";
    };
    agyBin = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      description = "Store path to the Nix-managed agy wrapper script.";
    };
  };

  config = lib.mkMerge [
    {
      my.pi.antigravityBridgeDir = extRoot;
      my.pi.agyBin = agyBinPath;
    }
    (lib.mkIf cfg.enable {
      home.packages = [ agyWrapper ];

      # Expose AGY_BIN to interactive shells and systemd --user without ~/.pi/agent/env.
      home.sessionVariables.AGY_BIN = agyBinPath;

      # Lightweight symlinkJoin wrapper around pi (reuses cached pi-coding-agent without
      # rebuilding from source) so CLI invocations always default to the Nix agy wrapper
      # even if ~/.local/bin precedes ~/.nix-profile/bin in PATH.
      my.pi.overrides = lib.mkAfter [
        (piPkg: (pkgs.symlinkJoin {
          name = "${piPkg.name}-with-agy";
          paths = [ piPkg ];
          nativeBuildInputs = [ pkgs.makeWrapper ];
          passthru = piPkg.passthru or { };
          postBuild = ''
            rm "$out/bin/pi"
            makeWrapper "${piPkg}/bin/pi" "$out/bin/pi" \
              --set-default AGY_BIN "${agyBinPath}"
          '';
        }) // {
          inherit (piPkg) version;
        })
      ];

      home.file = {
        ".pi/agent/extensions/${pkgName}".source = extRoot;
        ".pi/extensions-data/estebanforge/${pkgName}/direct-tools.txt".source = ./direct-tools.txt;
        ".pi/extensions-data/estebanforge/${pkgName}/prompt-append.md".source = ./prompt-append.md;
      } // lib.optionalAttrs pkgs.stdenv.isLinux {
        # Ensure pi-web.service picks up AGY_BIN immediately on restart without relogin.
        ".config/systemd/user/pi-web.service.d/agy.conf".text = ''
          [Service]
          Environment=AGY_BIN=${agyBinPath}
        '';
      };
    })
  ];
}
