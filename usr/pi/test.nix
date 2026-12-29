# Run with:
#   . ./scripts/main.sh
#   nix --extra-experimental-features nix-command eval -f usr/pi/test.nix
let
  pkgs = import <nixpkgs> { };
  inherit (pkgs) lib;
  existingDir = toString ./.;
  existingFile = toString ./default.nix;

  evalPi = extra: (import <home-manager/modules> {
    inherit pkgs;
    configuration = lib.recursiveUpdate {
      imports = [
        ../../modules
        ./default.nix
      ];
      home = {
        username = "dummy";
        homeDirectory = "/tmp/pi-module-test";
        stateVersion = "26.05";
      };
      my.pi = {
        dataDir = "/tmp/pi-module-test-nonexistent-data";
        vaultDir = "/tmp/pi-module-test-nonexistent-vault";
      };
    } extra;
  }).config;

  preMigration = evalPi { };
  disabled = evalPi { my.pi.enable = false; };
  withOverride = evalPi {
    my.pi.overrides = [
      (pkg: pkg.overrideAttrs (old: { passthru = (old.passthru or { }) // { testPatched = true; }; }))
    ];
  };
  # Point dataDir/vaultDir at this directory so known filenames exist:
  # we check that an existing target (default.nix) gets linked only if present.
  # For full link verification, test with a real fixture dir that contains
  # sessions & auth.json? Instead, verify via existing files by checking
  # preMigration omits missing links and stignore is populated.
  modelsText = preMigration.home.file.".pi/agent/models.json".text;
  settingsText = preMigration.home.file.".pi/agent/settings.json".text;
  stignore = preMigration.my.syncthing.Gist-stignore;
  agyPkgName = "pi-" + "antigravity" + "-bridge";
  expectedExtensions = [
    ".pi/agent/extensions/response-time/index.ts"
    ".pi/agent/extensions/skill-stats/index.ts"
    ".pi/agent/extensions/pi-auto-rename"
    ".pi/agent/extensions/pi-learn"
    ".pi/agent/extensions/pi-co-authored-by"
    ".pi/agent/extensions/pi-language-tutor"
    ".pi/agent/extensions/${agyPkgName}"
    ".pi/agent/extensions/pi-hermes-memory"
    ".pi/agent/extensions/pi-heuristic-notify/index.ts"
    ".pi/agent/extensions/pi-noctalia-sessions"
  ];
  expectedSkills = [
    ".pi/agent/skills/humanizer-zh"
  ];
in
lib.debug.throwTestFailures {
  failures = lib.runTests {
    test-finalPackage-version = {
      expr = preMigration.my.pi.finalPackage.version;
      expected = "1.10.0";
    };
    test-overrides-applied = {
      expr = withOverride.my.pi.finalPackage.passthru.testPatched or false;
      expected = true;
    };
    test-stignore-protects-sqlite-and-locks = {
      expr =
        builtins.elem "/Data/pi/pi-hermes-memory/sessions.db" stignore
        && builtins.elem "/Data/pi/pi-hermes-memory/sessions.db-*" stignore
        && builtins.elem "/Data/pi/pi-hermes-memory/.consolidation-locks" stignore
        && builtins.elem "/Data/pi/.pi-hermes-locks.*" stignore
        && builtins.elem "/Data/pi/pi-language-tutor/*.tmp" stignore;
      expected = true;
    };
    test-pre-migration-skips-missing-symlinks = {
      expr =
        !(preMigration.home.file ? ".pi/agent/sessions")
        && !(preMigration.home.file ? ".pi/agent/auth.json")
        && !(preMigration.home.file ? ".pi/agent/pi-hermes-memory")
        && !(preMigration.home.file ? ".config/pi-web/env")
        && !(preMigration.home.file ? ".gemini/antigravity-cli/antigravity-oauth-token");
      expected = true;
    };
    test-models-json-has-no-api-keys = {
      expr =
        (builtins.fromJSON modelsText).providers ? deepseek-jw
        && !(lib.hasInfix "apiKey" modelsText);
      expected = true;
    };
    test-settings-json-preserves-unmanaged-packages = {
      expr =
        let
          parsed = builtins.fromJSON settingsText;
        in
        parsed.defaultProvider == "antigravity"
        && !(parsed ? packages)
        && !(parsed ? extensions);
      expected = true;
    };
    test-all-migrated-extensions-wired = {
      expr =
        lib.all (p: preMigration.home.file ? ${p}) expectedExtensions
        && lib.all (p: preMigration.home.file ? ${p}) expectedSkills
        && !(preMigration.home.file ? ".pi/agent/extensions/agy-env/index.ts")
        && !(preMigration.home.file ? ".pi/agent/env")
        && (preMigration.home.file ? ".pi/agent/auto-rename.json")
        && (preMigration.home.file ? ".pi/agent/pi-heuristic-notify.json")
        && (preMigration.home.file ? ".pi/extensions-data/estebanforge/${agyPkgName}/direct-tools.txt")
        && (preMigration.home.file ? ".pi/extensions-data/estebanforge/${agyPkgName}/prompt-append.md")
        && (preMigration.home.sessionVariables.AGY_BIN or "") == preMigration.my.pi.agyBin
        && lib.hasInfix "Environment=AGY_BIN=" (preMigration.home.file.".config/systemd/user/pi-web.service.d/agy.conf".text or "");
      expected = true;
    };
    test-disabled-emits-nothing = {
      expr =
        !(builtins.any (p: lib.hasPrefix "pi-coding-agent" (p.name or "")) disabled.home.packages)
        && !(builtins.any (p: (p.name or "") == "agy") disabled.home.packages)
        && !(disabled.home.sessionVariables ? AGY_BIN)
        && !(disabled.home.file ? ".config/systemd/user/pi-web.service.d/agy.conf")
        && !(disabled.home.file ? ".pi/agent/APPEND_SYSTEM.md")
        && !(disabled.home.file ? ".pi/agent/settings.json")
        && !(disabled.home.file ? ".pi/agent/models.json")
        && !(lib.any (p: disabled.home.file ? ${p}) expectedExtensions)
        && !(lib.any (p: disabled.home.file ? ${p}) expectedSkills)
        && disabled.my.syncthing.Gist-stignore == [ ];
      expected = true;
    };
    test-existing-vault-and-data-dirs-not-copied-to-store = {
      # Ensure options accept plain strings without turning them into store paths.
      expr =
        preMigration.my.pi.dataDir == "/tmp/pi-module-test-nonexistent-data"
        && preMigration.my.pi.vaultDir == "/tmp/pi-module-test-nonexistent-vault"
        && builtins.pathExists existingDir
        && builtins.pathExists existingFile;
      expected = true;
    };
  };
}
