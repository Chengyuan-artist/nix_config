{ config, lib, ... }:
let
  cfg = config.my.pi;

  # Link only when the backing Syncthing path already exists on disk.
  # This keeps `home-manager switch` safe BEFORE initial data migration
  # (so ~/Gist/.stignore can be applied first without colliding with existing
  # unmanaged files under ~/.pi/agent) and auto-links on fresh machines once
  # Syncthing finishes syncing ~/Gist.
  syncedLinks = {
    # --- Mutable data (~/Gist/Data/pi) ---
    # Whole-directory symlinks ensure atomic temp-file + rename writes
    # inside each directory stay inside Syncthing rather than breaking symlinks.
    ".pi/agent/sessions" = "${cfg.dataDir}/sessions";
    ".pi/agent/pi-hermes-memory" = "${cfg.dataDir}/pi-hermes-memory";
    ".pi/agent/projects-memory" = "${cfg.dataDir}/projects-memory";
    ".pi/learn" = "${cfg.dataDir}/learn";

    # --- Secrets & private plugins (~/Gist/Vault/pi, Scheme A: never enters /nix/store) ---
    # Note: if `/login` replaces auth.json via atomic rename, move the updated
    # file back into Vault and re-run `home-manager switch` to restore the symlink.
    ".pi/agent/auth.json" = "${cfg.vaultDir}/auth.json";
    ".pi/agent/extensions/sub2api-pi-codex" = "${cfg.vaultDir}/sub2api-pi-codex";
    ".config/pi-web/env" = "${cfg.vaultDir}/pi-web.env";
    # web-push每次都会重新生成，先考虑去掉
    # ".pi/agent/web-push.json" = "${cfg.vaultDir}/web-push.json";
    ".gemini/antigravity-cli/antigravity-oauth-token" = "${cfg.vaultDir}/antigravity-oauth-token";
  };

  existingLinks = lib.filterAttrs (_: srcPath: builtins.pathExists srcPath) syncedLinks;
in
lib.mkIf cfg.enable {
  home.file = lib.mapAttrs (_: srcPath: {
    source = config.lib.file.mkOutOfStoreSymlink srcPath;
  }) existingLinks;

  my.syncthing.Gist-stignore = lib.mkAfter [
    # Pi Hermes Memory SQLite index & inter-process lock files (machine-local)
    "/Data/pi/pi-hermes-memory/sessions.db"
    "/Data/pi/pi-hermes-memory/sessions.db-*"
    "/Data/pi/pi-hermes-memory/sessions.db.corrupt-*"
    "/Data/pi/pi-hermes-memory/.consolidation-locks"
    "/Data/pi/pi-hermes-memory/.pi-hermes-locks.*"
    "/Data/pi/.pi-hermes-locks.*"
    # Atomic-write temporary files from Pi plugins
    "/Data/pi/pi-language-tutor/*.tmp"
  ];
}
