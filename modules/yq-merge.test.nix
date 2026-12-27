# Run with:
#   . ./scripts/main.sh
#   nix --extra-experimental-features nix-command eval -f modules/yq-merge.test.nix
let
  pkgs = import <nixpkgs> { };
  inherit (pkgs) lib;
  hm = import <home-manager/modules> {
    inherit pkgs;
    configuration = {
      imports = [ ./yq-merge.nix ];
      home = {
        stateVersion = "26.05";
        username = "dummy";
        homeDirectory = "/tmp/yq-merge-test";
      };
      yq-merge.".pi/agent/settings.json" = {
        generator = builtins.toJSON;
        expr = {
          theme = "dark";
          nested = {
            a = 1;
          };
        };
        preOnChange = ''
          echo pre-hook
        '';
        postOnChange = ''
          echo post-hook
        '';
      };
    };
  };
  fileCfg = hm.config.home.file.".pi/agent/settings.json";
in
lib.debug.throwTestFailures {
  failures = lib.runTests {
    test-target = {
      expr = fileCfg.target;
      expected = ".pi/agent/yq-merge.settings.json";
    };
    test-text = {
      expr = builtins.fromJSON fileCfg.text;
      expected = {
        theme = "dark";
        nested = {
          a = 1;
        };
      };
    };
    test-onChange-paths-and-hooks = {
      expr =
        lib.hasInfix "/tmp/yq-merge-test/.pi/agent/settings.json" fileCfg.onChange
        && lib.hasInfix "/tmp/yq-merge-test/.pi/agent/yq-merge.settings.json" fileCfg.onChange
        && lib.hasInfix "echo pre-hook" fileCfg.onChange
        && lib.hasInfix "echo post-hook" fileCfg.onChange;
      expected = true;
    };
  };
}
