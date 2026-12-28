{ config, pkgs, lib, ... }:
let
  cfg = config.my.pi;
  sources = import ../../npins { input = ./sources.json; };
  # Pi updates independently of the main nixpkgs pin.
  pipkgs = import sources.nixpkgs { inherit (pkgs.stdenv.hostPlatform) system; };
in
{
  imports = [
    ./sync.nix
    ./providers.nix
    ./extensions
    ./skills
  ];

  options.my.pi = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to manage Pi coding agent configuration, package, and Syncthing links.";
    };

    installPackage = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to install the pinned pi-coding-agent package via Home Manager.";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/Gist/Data/pi";
      description = ''
        Syncthing-backed directory for mutable Pi data (sessions, memory, learn).
        Must be a string path (never a Nix path literal).
      '';
    };

    vaultDir = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/Gist/Vault/pi";
      description = ''
        Syncthing-backed directory for Pi secrets (auth.json, env, site keys).
        Linked out-of-store so credentials never enter /nix/store.
        Must be a string path (never a Nix path literal).
      '';
    };

    overrides = lib.mkOption {
      type = lib.types.listOf (lib.types.functionTo lib.types.package);
      default = [ ];
      description = "Package transformations applied left to right to the pinned Pi CLI.";
    };

    finalPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      description = "Pi CLI after applying my.pi.overrides.";
    };
  };

  config = lib.mkMerge [
    {
      my.pi.finalPackage = lib.foldl' (pkg: override: override pkg) pipkgs.pi-coding-agent cfg.overrides;
    }
    (lib.mkIf cfg.enable {
      home.packages = lib.mkIf cfg.installPackage [
        cfg.finalPackage
      ];

      home.file.".pi/agent/APPEND_SYSTEM.md".source = ./APPEND_SYSTEM.md;

      # Deep-merge only stable user preferences; leave `packages`, `extensions`,
      # and runtime-updated fields untouched until plugins are migrated to Nix.
      yq-merge.".pi/agent/settings.json" = {
        generator = builtins.toJSON;
        expr = {
          theme = "dark";
          defaultProvider = "antigravity";
          defaultModel = "gemini-4-neon";
          defaultThinkingLevel = "low";
          hideThinkingBlock = false;
          fullscreenExitOutput = "resume-hint";
          notices = {
            cacheMisses = true;
            cacheWarming = true;
            compactionCosts = true;
            reasoningDrops = true;
          };
        };
      };
    })
  ];
}
