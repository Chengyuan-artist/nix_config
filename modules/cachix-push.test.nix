# Run with:
#   . ./scripts/main.sh
#   nix --extra-experimental-features nix-command eval -f modules/cachix-push.test.nix
let
  pkgs = import <nixpkgs> {};
  inherit (pkgs) lib;
  existingFile = toString ./cachix-push.nix;

  evalCachix = settings: (import <home-manager/modules> {
    inherit pkgs;
    configuration = {
      imports = [ ./cachix-push.nix ];
      home = {
        username = "dummy";
        homeDirectory = "/tmp/cachix-push-test";
        stateVersion = "26.05";
      };
      cachix_name = "demo-cache";
      # Only file existence is checked; the activation script is never run.
      cachix_dhall = existingFile;
      cachix_packages = [ pkgs.hello ];
    } // settings;
  }).config;

  enabled = evalCachix {};
  emptyName = evalCachix { cachix_name = ""; };
  missingDhall = evalCachix { cachix_dhall = "${existingFile}.missing"; };
  emptyPackages = evalCachix { cachix_packages = lib.mkForce []; };
in lib.debug.throwTestFailures {
  failures = lib.runTests {
    test-enabled-creates-push-hook = {
      expr = enabled.home.activation ? cachix_push;
      expected = true;
    };
    test-enabled-script-references-package-and-cache = {
      expr = let
        script = builtins.unsafeDiscardStringContext enabled.home.activation.cachix_push.data;
        helloPath = builtins.unsafeDiscardStringContext (toString pkgs.hello);
      in
        lib.hasInfix helloPath script
        && lib.hasInfix "demo-cache" script;
      expected = true;
    };
    test-existing-dhall-uses-out-of-store-symlink = {
      expr =
        (enabled.xdg.configFile ? "cachix/cachix.dhall")
        && lib.isDerivation enabled.xdg.configFile."cachix/cachix.dhall".source
        && lib.hasInfix "ln -s" (builtins.unsafeDiscardStringContext enabled.xdg.configFile."cachix/cachix.dhall".source.buildCommand);
      expected = true;
    };
    test-empty-name-skips-push-but-keeps-symlink = {
      expr =
        !(emptyName.home.activation ? cachix_push)
        && (emptyName.xdg.configFile ? "cachix/cachix.dhall");
      expected = true;
    };
    test-missing-dhall-skips-push-and-symlink = {
      expr =
        !(missingDhall.home.activation ? cachix_push)
        && !(missingDhall.xdg.configFile ? "cachix/cachix.dhall");
      expected = true;
    };
    test-empty-packages-skips-push = {
      expr = emptyPackages.home.activation ? cachix_push;
      expected = false;
    };
  };
}
