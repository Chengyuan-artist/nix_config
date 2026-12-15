{ config, pkgs, lib, ... }:
let
  dhallExists = builtins.pathExists config.cachix_dhall;
  defaultCliDhall = "${config.xdg.configHome}/cachix/cachix.dhall";
  pushDir = "${config.xdg.configHome}/cachix_push";
  pushEnabled =
    (config.cachix_name != "")
    && dhallExists
    && (config.cachix_packages != [ ]);

  pushScript = ''
    run mkdir -p ${lib.escapeShellArg pushDir}
    ${lib.concatMapStrings (pkg: ''
      symlink=${lib.escapeShellArg "${pushDir}/${pkg.name}"}
      if [[ ! (-L "$symlink" && "$(${pkgs.coreutils}/bin/readlink "$symlink")" == ${lib.escapeShellArg "${pkg}"}) ]]; then
        echo "📦 ${pkg}"
        run ${pkgs.cachix}/bin/cachix -c ${lib.escapeShellArg config.cachix_dhall} push ${lib.escapeShellArg config.cachix_name} ${lib.escapeShellArg "${pkg}"}
        run ln -sfn ${lib.escapeShellArg "${pkg}"} "$symlink"
      fi
    '') config.cachix_packages}
  '';
in
{
  options = {
    cachix_packages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = ''
        Packages to push automatically to Cachix on activation when cachix_name
        is non-empty and cachix_dhall exists.
      '';
    };

    cachix_dhall = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/Gist/cachix/cachix.dhall";
      description = ''
        Path to cachix.dhall as a string (never a Nix path literal, to avoid
        copying credentials into /nix/store).
      '';
    };

    cachix_name = lib.mkOption {
      type = lib.types.str;
      default = "zcy";
      description = ''
        Target Cachix cache name. Leave empty to disable automatic push.
      '';
    };
  };

  config = {
    # Point default cachix CLI config at the Syncthing-synced file without
    # copying credentials into /nix/store.
    xdg.configFile."cachix/cachix.dhall" = lib.mkIf (dhallExists && config.cachix_dhall != defaultCliDhall) {
      source = config.lib.file.mkOutOfStoreSymlink config.cachix_dhall;
    };

    home.activation.cachix_push = lib.mkIf pushEnabled (
      lib.hm.dag.entryAfter [ "writeBoundary" ] pushScript
    );
  };
}
